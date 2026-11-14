import logging
from pathlib import Path

import numpy as np

from app.core.database import SessionLocal
from app.models.media import MediaAsset, MusicAnalysis
from app.services.object_storage import ObjectStorage
from app.tasks.celery_app import celery_app

logger = logging.getLogger(__name__)

NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
MAJOR_PROFILE = np.array(
    [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
)
MINOR_PROFILE = np.array(
    [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
)


def estimate_key(chroma: np.ndarray) -> str | None:
    profile = np.asarray(chroma, dtype=float).reshape(12)
    if not np.isfinite(profile).all() or np.std(profile) == 0:
        return None

    best: tuple[float, str] | None = None
    for mode, template in (("major", MAJOR_PROFILE), ("minor", MINOR_PROFILE)):
        for tonic, note in enumerate(NOTE_NAMES):
            candidate = np.roll(template, tonic)
            score = float(np.corrcoef(profile, candidate)[0, 1])
            if np.isfinite(score) and (best is None or score > best[0]):
                best = (score, f"{note} {mode}")
    return best[1] if best else None


@celery_app.task(name="app.tasks.music_analysis.analyze_audio")
def analyze_audio(analysis_id: str) -> None:
    db = SessionLocal()
    temp_path: str | None = None
    should_delete_temp = False

    try:
        analysis = db.query(MusicAnalysis).filter(
            MusicAnalysis.id == analysis_id
        ).first()
        if analysis is None:
            logger.warning("Music analysis %s no longer exists", analysis_id)
            return

        analysis.status = "processing"
        analysis.error_message = None
        db.commit()

        asset = db.query(MediaAsset).filter(
            MediaAsset.id == analysis.asset_id,
            MediaAsset.user_id == analysis.user_id,
        ).first()
        if asset is None:
            raise RuntimeError("Source audio asset was not found.")

        temp_path, should_delete_temp = ObjectStorage().materialize(asset.storage_key)

        # Import the heavier audio stack only inside the worker process.
        import librosa

        samples, sample_rate = librosa.load(temp_path, sr=22050, mono=True)
        if samples.size == 0:
            raise ValueError("The audio file contains no decodable samples.")

        tempo, beat_frames = librosa.beat.beat_track(
            y=samples,
            sr=sample_rate,
            trim=False,
        )
        bpm = float(np.asarray(tempo).reshape(-1)[0])
        beat_times = librosa.frames_to_time(
            beat_frames,
            sr=sample_rate,
        ).astype(float).tolist()

        chroma = librosa.feature.chroma_stft(y=samples, sr=sample_rate)
        key_estimate = estimate_key(np.mean(chroma, axis=1))
        rms = librosa.feature.rms(y=samples)
        centroid = librosa.feature.spectral_centroid(y=samples, sr=sample_rate)

        analysis.result_json = {
            "duration_seconds": round(float(samples.size / sample_rate), 3),
            "bpm": round(bpm, 2) if bpm > 0 else None,
            "key_estimate": key_estimate,
            "beat_count": len(beat_times),
            "beat_times_seconds": [round(value, 3) for value in beat_times[:1000]],
            "mean_rms": round(float(np.mean(rms)), 6),
            "mean_spectral_centroid_hz": round(float(np.mean(centroid)), 2),
            "sample_rate": int(sample_rate),
            "analysis_engine": "librosa",
        }
        analysis.status = "completed"
        db.commit()
    except Exception as exc:
        logger.exception("Audio analysis failed for %s", analysis_id)
        failed = db.query(MusicAnalysis).filter(
            MusicAnalysis.id == analysis_id
        ).first()
        if failed is not None:
            failed.status = "failed"
            failed.error_message = str(exc)[:1000]
            db.commit()
    finally:
        if should_delete_temp and temp_path:
            Path(temp_path).unlink(missing_ok=True)
        db.close()
