import pytest

from app.services.video_scenes import build_scene_prompt, build_scene_schedule


def test_schedule_covers_full_track():
    scenes = build_scene_schedule(23.4, 10)
    assert scenes[0]["start_seconds"] == 0
    assert scenes[-1]["end_seconds"] == pytest.approx(23.4)
    assert [scene["duration_seconds"] for scene in scenes] == [10, 10, 4]


def test_schedule_uses_minimum_provider_duration_for_short_tail():
    scenes = build_scene_schedule(11, 10)
    assert scenes[-1]["duration_seconds"] == 2
    assert scenes[-1]["end_seconds"] == 11
    assert scenes[-1]["start_seconds"] == 9


@pytest.mark.parametrize("duration", [0, 1.5, float("inf"), float("nan")])
def test_schedule_rejects_invalid_track_length(duration):
    with pytest.raises(ValueError):
        build_scene_schedule(duration, 10)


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

def test_fixed_five_second_provider_covers_track_and_keeps_full_clip_duration():
    scenes = build_scene_schedule(12.3, 5, fixed_provider_duration=True)
    assert [scene["start_seconds"] for scene in scenes] == [0, 5, 10]
    assert [scene["end_seconds"] for scene in scenes] == [5, 10, pytest.approx(12.3)]
    assert [scene["duration_seconds"] for scene in scenes] == [5, 5, 5]
