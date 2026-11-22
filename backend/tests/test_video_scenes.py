import pytest

from app.services.video_scenes import build_scene_prompt, build_scene_schedule


def test_schedule_covers_full_track_without_gaps_or_overlaps():
    scenes = build_scene_schedule(23.4, 5)
    assert [scene["start_seconds"] for scene in scenes] == [
        0,
        5,
        10,
        15,
        20,
    ]
    assert scenes[-1]["end_seconds"] == pytest.approx(23.4)
    assert [scene["duration_seconds"] for scene in scenes] == [5, 5, 5, 5, 4]

    for previous, current in zip(scenes, scenes[1:]):
        assert previous["end_seconds"] == pytest.approx(current["start_seconds"])


def test_schedule_keeps_short_final_scene_contiguous():
    scenes = build_scene_schedule(11, 5)
    assert len(scenes) == 3
    assert scenes[-1]["start_seconds"] == 10
    assert scenes[-1]["end_seconds"] == 11
    assert scenes[-1]["duration_seconds"] == 1


@pytest.mark.parametrize("duration", [0, 0.5, float("inf"), float("nan")])
def test_schedule_rejects_invalid_track_length(duration):
    with pytest.raises(ValueError):
        build_scene_schedule(duration, 5)


def test_schedule_rejects_unsupported_clip_duration():
    with pytest.raises(ValueError):
        build_scene_schedule(30, 7)


def test_prompt_includes_character_instrument_and_frame():
    prompt = build_scene_prompt(
        concept="Concert at night",
        character_name="Dara",
        instrument="guitar",
        appearance="black jacket and long hair",
        aspect_ratio="16:9",
        bpm=120,
        start_seconds=15,
    )
    assert "Dara" in prompt
    assert "guitar" in prompt
    assert "120 BPM" in prompt
    assert "15.0 seconds" in prompt
