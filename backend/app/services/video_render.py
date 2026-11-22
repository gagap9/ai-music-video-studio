class VideoRenderError(ValueError):
    """Invalid final video composition configuration."""


def render_dimensions(aspect_ratio: str) -> tuple[int, int]:
    if aspect_ratio == "16:9":
        return 1280, 720
    if aspect_ratio == "9:16":
        return 720, 1280
    raise VideoRenderError("Final rendering supports only 16:9 or 9:16 projects.")


def build_filter_graph(
    scene_durations: list[float],
    *,
    width: int,
    height: int,
    fps: int,
    audio_input_index: int,
    total_duration: float,
) -> str:
    if not scene_durations or any(value <= 0 for value in scene_durations):
        raise VideoRenderError("At least one positive-duration scene is required.")
    if width <= 0 or height <= 0 or fps <= 0 or total_duration <= 0:
        raise VideoRenderError("Video dimensions, frame rate, and duration must be positive.")

    filters: list[str] = []
    concat_inputs: list[str] = []

    for index, duration in enumerate(scene_durations):
        label = f"v{index}"
        filters.append(
            f"[{index}:v:0]"
            f"trim=start=0:duration={duration:.6f},"
            "setpts=PTS-STARTPTS,"
            f"scale={width}:{height}:force_original_aspect_ratio=increase,"
            f"crop={width}:{height},"
            "setsar=1,"
            f"fps={fps},"
            "format=yuv420p"
            f"[{label}]"
        )
        concat_inputs.append(f"[{label}]")

    filters.append(
        "".join(concat_inputs)
        + f"concat=n={len(scene_durations)}:v=1:a=0[vout]"
    )
    filters.append(
        f"[{audio_input_index}:a:0]"
        f"atrim=duration={total_duration:.6f},"
        "asetpts=PTS-STARTPTS,"
        "aresample=async=1:first_pts=0"
        "[aout]"
    )
    return ";".join(filters)
