import math


def build_scene_schedule(
    total_duration_seconds: float,
    scene_duration_seconds: int,
    *,
    fixed_provider_duration: bool = False,
) -> list[dict[str, float | int]]:
    """Split a track into provider-supported clips while covering its full timeline."""
    if not math.isfinite(total_duration_seconds) or total_duration_seconds < 2:
        raise ValueError("The analyzed music track must be at least 2 seconds long.")
    if scene_duration_seconds not in (5, 10, 15):
        raise ValueError("Scene duration must be 5, 10, or 15 seconds.")
    if fixed_provider_duration and scene_duration_seconds != 5:
        raise ValueError("This provider generates fixed five-second clips.")

    scenes: list[dict[str, float | int]] = []
    cursor = 0.0
    sequence = 1

    while cursor < total_duration_seconds:
        if fixed_provider_duration:
            # Alibaba Wan 2.2 I2V Flash always generates 5 seconds. The final
            # renderer trims the overhang to end_seconds - start_seconds.
            generated_duration = scene_duration_seconds
            end = min(total_duration_seconds, cursor + generated_duration)
        else:
            remaining = total_duration_seconds - cursor
            if remaining < 2:
                # The provider does not accept a clip shorter than two seconds.
                # Start the final clip slightly earlier; the final render will trim overlaps.
                cursor = max(0.0, total_duration_seconds - 2.0)
                remaining = total_duration_seconds - cursor
            generated_duration = min(
                scene_duration_seconds,
                max(2, math.ceil(remaining)),
            )
            end = min(total_duration_seconds, cursor + generated_duration)

        scenes.append(
            {
                "sequence": sequence,
                "start_seconds": round(cursor, 3),
                "end_seconds": round(end, 3),
                "duration_seconds": int(generated_duration),
            }
        )
        sequence += 1
        cursor = end

    return scenes


def build_scene_prompt(
    *,
    concept: str,
    character_name: str,
    instrument: str,
    appearance: str | None,
    aspect_ratio: str,
    bpm: float | None,
    start_seconds: float,
) -> str:
    details = f" Character appearance: {appearance.strip()}." if appearance else ""
    tempo = f" The music is approximately {bpm:.0f} BPM; let body and camera movement feel rhythm-aware." if bpm else ""
    concept_text = concept.strip() or "A cinematic live-band performance music video."
    prompt = (
        f"{concept_text} Create one continuous cinematic shot for a music video. "
        f"Show {character_name} visibly performing on {instrument}, with believable "
        "instrument handling, plausible hand placement, natural posture and controlled "
        "body movement. Preserve the same face, hairstyle, clothing and instrument identity "
        f"as the reference image.{details}{tempo} "
        f"Scene position: approximately {start_seconds:.1f} seconds into the song. "
        f"Compose for {aspect_ratio}. Dynamic but stable camera movement, coherent lighting, "
        "realistic anatomy, detailed environment, no cuts within this shot, no text, no logos, "
        "no subtitles. Instrument performance should look plausible; exact beat-level finger "
        "synchronization is not guaranteed by image-to-video generation."
    )
    return prompt[:4900]
