"""Discovery-driven multi-platform WebCross icon generator and injector.

Discovers icon targets from each platform's own manifests and resource trees
instead of hardcoding density tables or pixel matrices:
  - Android: `mipmap-anydpi-v26/*.xml` adaptive icon manifests + all `mipmap-*`
    densities matching discovered icon families (size read from target PNG IHDR).
  - iOS: `Assets.xcassets/**/*.appiconset` and `LaunchIcon*.imageset` via
    `Contents.json` (size read from existing PNG IHDR or `size * scale`).
  - HarmonyOS: `AppScope/app.json5` and `entry/src/main/module.json5`
    (`layered-image` JSON + `startWindowIcon` + module `icon.png`, size read from
    target PNG IHDR).

Renders every PNG from the single 1024x1024 transparent alpha mask
`app/tool/webcross/brand/assets/icon.png` (fast path via numpy when available,
with pure-stdlib PNG fallback) and derives Android's monochrome vector icon
directly from `icon.svg`.
"""

from __future__ import annotations

from dataclasses import dataclass
import json
import math
from pathlib import Path
import re
import struct
import xml.etree.ElementTree as ET
import zlib

try:
    import numpy as _np
except ImportError:  # pragma: no cover - stdlib fallback path
    _np = None

PNG_SIG = b"\x89PNG\r\n\x1a\n"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
TOKEN_RE = re.compile(r"[MLCZ]|-?\d+(?:\.\d+)?")
IOS_LAUNCH_POINTS = 160
IOS_LAUNCH_MARK_FILL = 64.0 / 72.0  # Matches WebCrossMotion's visible mark at rest.


@dataclass(frozen=True)
class IconVariant:
    name: str
    bg_from: tuple[int, int, int]
    bg_to: tuple[int, int, int]
    fg: tuple[int, int, int]

    @property
    def bg_from_hex(self) -> str:
        return "#FF{:02X}{:02X}{:02X}".format(*self.bg_from)

    @property
    def bg_to_hex(self) -> str:
        return "#FF{:02X}{:02X}{:02X}".format(*self.bg_to)


VARIANTS: dict[str, IconVariant] = {
    # Default install icon (`mist` slot): crisp paper-white plate with ink OrbitalMark.
    "default": IconVariant("default", (0xFF, 0xFF, 0xFF), (0xF7, 0xF7, 0xF8), (0x0A, 0x0A, 0x0A)),
    # Night slot: warm obsidian dark plate with warm-white OrbitalMark.
    "night": IconVariant("night", (0x17, 0x18, 0x1D), (0x10, 0x11, 0x14), (0xF5, 0xF5, 0xF4)),
    # Frost slot: WebCross oxide-orange brand gradient with crisp white OrbitalMark.
    "frost": IconVariant("frost", (0xFF, 0x6B, 0x35), (0xEA, 0x58, 0x0C), (0xFF, 0xFF, 0xFF)),
    # Ink slot: warm obsidian dark plate with lifted oxide-orange OrbitalMark.
    "ink": IconVariant("ink", (0x17, 0x18, 0x1D), (0x10, 0x11, 0x14), (0xFF, 0x8A, 0x4A)),
}


def resolve_variant(token: str) -> tuple[IconVariant, bool]:
    """Maps a resource/directory name to a WebCross variant. Returns (variant, recognized)."""
    low = token.lower()
    for key in ("night", "frost", "ink"):
        if re.search(rf"(?:^|[_\-./]){key}(?:$|[_\-./])", low) or low.endswith(key):
            return VARIANTS[key], True
    if (
        "mist" in low
        or low in {"", "default", "ic_launcher", "appicon", "layered_image", "icon", "start_icon"}
        or low.startswith("ic_launcher_")
    ):
        # Known default aliases (`ic_launcher_round`, `ic_launcher_foreground`, `LaunchIconMist`).
        if any(k in low for k in ("mist", "foreground", "round", "background", "monochrome")) or low in {
            "",
            "default",
            "ic_launcher",
            "appicon",
            "layered_image",
            "icon",
            "start_icon",
        }:
            return VARIANTS["default"], True
    return VARIANTS["default"], False


def read_png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()
    if len(data) < 24 or data[:8] != PNG_SIG or data[12:16] != b"IHDR":
        raise ValueError(f"Invalid PNG header: {path}")
    return struct.unpack(">II", data[16:24])


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def decode_rgba_png(path: Path) -> tuple[int, int, bytes]:
    """Decodes an 8-bit RGBA PNG into flat row-major RGBA bytes using stdlib only."""
    raw = path.read_bytes()
    if raw[:8] != PNG_SIG:
        raise ValueError(f"Not a PNG file: {path}")
    pos = 8
    width = height = 0
    bit_depth = color_type = 0
    idat = bytearray()
    while pos < len(raw):
        length = struct.unpack(">I", raw[pos : pos + 4])[0]
        ctype = raw[pos + 4 : pos + 8]
        chunk = raw[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if bit_depth != 8 or color_type != 6:
        raise ValueError(f"Master icon must be 8-bit RGBA PNG, got depth={bit_depth} type={color_type}")
    decomp = zlib.decompress(bytes(idat))
    bpp = 4
    stride = width * bpp
    out = bytearray(height * stride)
    prev = bytearray(stride)
    idx = 0
    for y in range(height):
        flt = decomp[idx]
        idx += 1
        row = bytearray(decomp[idx : idx + stride])
        idx += stride
        if flt == 1:
            for x in range(bpp, stride):
                row[x] = (row[x] + row[x - bpp]) & 0xFF
        elif flt == 2:
            for x in range(stride):
                row[x] = (row[x] + prev[x]) & 0xFF
        elif flt == 3:
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + ((left + prev[x]) >> 1)) & 0xFF
        elif flt == 4:
            for x in range(stride):
                a = row[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + _paeth(a, b, c)) & 0xFF
        elif flt != 0:
            raise ValueError(f"Unsupported PNG filter {flt}")
        out[y * stride : (y + 1) * stride] = row
        prev = row
    return width, height, bytes(out)


def encode_rgba_png(width: int, height: int, rgba_bytes: bytes) -> bytes:
    stride = width * 4
    if _np is not None:
        arr = _np.frombuffer(rgba_bytes, dtype=_np.uint8).reshape((height, stride))
        prefixed = _np.empty((height, stride + 1), dtype=_np.uint8)
        prefixed[:, 0] = 0
        prefixed[:, 1:] = arr
        raw_scanlines = prefixed.tobytes()
    else:
        buf = bytearray((stride + 1) * height)
        for y in range(height):
            buf[y * (stride + 1)] = 0
            buf[y * (stride + 1) + 1 : (y + 1) * (stride + 1)] = rgba_bytes[y * stride : (y + 1) * stride]
        raw_scanlines = bytes(buf)

    def chunk(ctype: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", zlib.crc32(ctype + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return PNG_SIG + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw_scanlines, level=6)) + chunk(b"IEND", b"")


class IconRenderer:
    """Renders WebCross OrbitalMark icons at any requested resolution from `icon.png`."""

    def __init__(self, master_png: Path) -> None:
        w, h, rgba = decode_rgba_png(master_png)
        if _np is not None:
            arr = _np.frombuffer(rgba, dtype=_np.uint8).reshape((h, w, 4))
            alpha = arr[:, :, 3].astype(_np.float32) / 255.0
            ys, xs = _np.nonzero(alpha > 0.01)
            y0, y1 = int(ys.min()), int(ys.max()) + 1
            x0, x1 = int(xs.min()), int(xs.max()) + 1
            # Square crop around the optical centre so aspect ratio stays exact.
            crop_h, crop_w = y1 - y0, x1 - x0
            side = max(crop_h, crop_w)
            square = _np.zeros((side, side), dtype=_np.float32)
            oy = (side - crop_h) // 2
            ox = (side - crop_w) // 2
            square[oy : oy + crop_h, ox : ox + crop_w] = alpha[y0:y1, x0:x1]
            self._alpha_np = square
            self._side = side
        else:
            self._alpha_np = None
            self._raw_alpha = [rgba[i + 3] / 255.0 for i in range(0, len(rgba), 4)]
            self._src_w = w
            self._src_h = h
            visible = [i for i, alpha in enumerate(self._raw_alpha) if alpha > 0.01]
            x0 = min(i % w for i in visible)
            x1 = max(i % w for i in visible) + 1
            self._mark_bounds = (x0, visible[0] // w, x1, visible[-1] // w + 1)
        self._cache: dict[tuple, bytes] = {}

    def _fit_mask_np(self, w: int, h: int, fill_ratio: float):
        """Places the square OrbitalMark alpha mask centred inside (w, h) at `fill_ratio`."""
        target = max(1, int(round(min(w, h) * fill_ratio)))
        src = self._alpha_np
        s = self._side
        # Area-like supersampled bilinear resize into target x target.
        samples = 2 if target < s // 2 else 1
        out_t = _np.zeros((target, target), dtype=_np.float32)
        for sy in range(samples):
            fy = ((_np.arange(target, dtype=_np.float32) + (sy + 0.5) / samples) * (s / target) - 0.5).clip(0, s - 1.001)
            y0 = fy.astype(_np.int32)
            wy = (fy - y0)[:, None]
            for sx in range(samples):
                fx = ((_np.arange(target, dtype=_np.float32) + (sx + 0.5) / samples) * (s / target) - 0.5).clip(
                    0, s - 1.001
                )
                x0 = fx.astype(_np.int32)
                wx = (fx - x0)[None, :]
                v00 = src[y0[:, None], x0[None, :]]
                v01 = src[y0[:, None], x0[None, :] + 1]
                v10 = src[y0[:, None] + 1, x0[None, :]]
                v11 = src[y0[:, None] + 1, x0[None, :] + 1]
                out_t += (v00 * (1 - wx) + v01 * wx) * (1 - wy) + (v10 * (1 - wx) + v11 * wx) * wy
        out_t /= samples * samples
        canvas = _np.zeros((h, w), dtype=_np.float32)
        oy = (h - target) // 2
        ox = (w - target) // 2
        canvas[oy : oy + target, ox : ox + target] = out_t
        return canvas

    def _gradient_np(self, w: int, h: int, variant: IconVariant):
        # Diagonal linear gradient matching Android's (7.57, -5.87) -> (100.43, 113.87) / 108.
        yy, xx = _np.mgrid[0:h, 0:w].astype(_np.float32)
        u = (xx + 0.5) / max(w, 1)
        v = (yy + 0.5) / max(h, 1)
        dx = (100.43 - 7.57) / 108.0
        dy = (113.87 + 5.87) / 108.0
        t = ((u - 7.57 / 108.0) * dx + (v + 5.87 / 108.0) * dy) / (dx * dx + dy * dy)
        t = _np.clip(t, 0.0, 1.0)[:, :, None]
        c0 = _np.array(variant.bg_from, dtype=_np.float32)[None, None, :]
        c1 = _np.array(variant.bg_to, dtype=_np.float32)[None, None, :]
        return c0 * (1.0 - t) + c1 * t

    def render(self, role: str, variant: IconVariant, width: int, height: int) -> bytes:
        key = (role, variant.name, width, height)
        if key in self._cache:
            return self._cache[key]
        if _np is not None:
            png = self._render_np(role, variant, width, height)
        else:
            png = self._render_stdlib(role, variant, width, height)
        self._cache[key] = png
        return png

    def _render_np(self, role: str, variant: IconVariant, w: int, h: int) -> bytes:
        rgba = _np.zeros((h, w, 4), dtype=_np.float32)
        fg_rgb = _np.array(variant.fg, dtype=_np.float32)[None, None, :]

        if role == "adaptive_bg":
            rgba[:, :, :3] = self._gradient_np(w, h, variant)
            rgba[:, :, 3] = 255.0
        elif role in ("adaptive_fg", "ios_launch_mark"):
            fill = IOS_LAUNCH_MARK_FILL if role == "ios_launch_mark" else 64.0 / 108.0
            mask = self._fit_mask_np(w, h, fill)
            rgba[:, :, :3] = fg_rgb
            rgba[:, :, 3] = mask * 255.0
        elif role in ("solid_tile", "round_tile"):
            bg = self._gradient_np(w, h, variant)
            mask = self._fit_mask_np(w, h, 0.78)[:, :, None]
            rgba[:, :, :3] = bg * (1.0 - mask) + fg_rgb * mask
            if role == "round_tile":
                yy, xx = _np.mgrid[0:h, 0:w].astype(_np.float32)
                r = min(w, h) * 0.5
                dist = _np.sqrt((xx + 0.5 - w * 0.5) ** 2 + (yy + 0.5 - h * 0.5) ** 2)
                edge = _np.clip(r - dist + 0.5, 0.0, 1.0)
                rgba[:, :, 3] = edge * 255.0
            else:
                rgba[:, :, 3] = 255.0
        elif role == "splash_badge":
            # HarmonyOS start_icon: centred rounded tile (540/648 = 83.3%) on transparent page.
            inner = 540.0 / 648.0
            half = min(w, h) * inner * 0.5
            radius = half * 0.44  # Smooth iOS/HarmonyOS-style rounded square corner.
            yy, xx = _np.mgrid[0:h, 0:w].astype(_np.float32)
            qx = _np.abs(xx + 0.5 - w * 0.5) - (half - radius)
            qy = _np.abs(yy + 0.5 - h * 0.5) - (half - radius)
            sdf = _np.sqrt(_np.maximum(qx, 0.0) ** 2 + _np.maximum(qy, 0.0) ** 2) + _np.minimum(
                _np.maximum(qx, qy), 0.0
            ) - radius
            tile_alpha = _np.clip(0.5 - sdf, 0.0, 1.0)
            bg = self._gradient_np(w, h, variant)
            mask = self._fit_mask_np(w, h, inner * 0.78)[:, :, None]
            rgba[:, :, :3] = bg * (1.0 - mask) + fg_rgb * mask
            rgba[:, :, 3] = tile_alpha * 255.0
        else:
            raise ValueError(f"Unknown icon render role: {role}")

        out_u8 = _np.clip(_np.rint(rgba), 0, 255).astype(_np.uint8)
        return encode_rgba_png(w, h, out_u8.tobytes())

    def _render_stdlib(self, role: str, variant: IconVariant, w: int, h: int) -> bytes:  # pragma: no cover
        if role == "ios_launch_mark":
            return self._render_ios_launch_mark_stdlib(variant, w, h)
        out = bytearray(w * h * 4)
        fill = 64.0 / 108.0 if role == "adaptive_fg" else 0.78
        if role == "splash_badge":
            fill = (540.0 / 648.0) * 0.78
        target = max(1, int(round(min(w, h) * fill)))
        ox = (w - target) // 2
        oy = (h - target) // 2
        for y in range(h):
            for x in range(w):
                a = 0.0
                if role != "adaptive_bg" and ox <= x < ox + target and oy <= y < oy + target:
                    sx = min(self._src_w - 1, int((x - ox + 0.5) * self._src_w / target))
                    sy = min(self._src_h - 1, int((y - oy + 0.5) * self._src_h / target))
                    a = self._raw_alpha[sy * self._src_w + sx]
                idx = (y * w + x) * 4
                if role == "adaptive_fg":
                    out[idx : idx + 4] = bytes([variant.fg[0], variant.fg[1], variant.fg[2], int(round(a * 255))])
                else:
                    t = min(1.0, max(0.0, (x / max(w, 1) + y / max(h, 1)) * 0.5))
                    r = int(round((variant.bg_from[0] * (1 - t) + variant.bg_to[0] * t) * (1 - a) + variant.fg[0] * a))
                    g = int(round((variant.bg_from[1] * (1 - t) + variant.bg_to[1] * t) * (1 - a) + variant.fg[1] * a))
                    b = int(round((variant.bg_from[2] * (1 - t) + variant.bg_to[2] * t) * (1 - a) + variant.fg[2] * a))
                    alpha = 255
                    if role == "round_tile":
                        d = math.hypot(x + 0.5 - w * 0.5, y + 0.5 - h * 0.5)
                        alpha = int(round(min(1.0, max(0.0, min(w, h) * 0.5 - d + 0.5)) * 255))
                    out[idx : idx + 4] = bytes([r, g, b, alpha])
        return encode_rgba_png(w, h, bytes(out))

    def _render_ios_launch_mark_stdlib(self, variant: IconVariant, w: int, h: int) -> bytes:
        width = self._src_w
        x0, y0, x1, y1 = self._mark_bounds
        source_w, source_h = x1 - x0, y1 - y0
        side = max(source_w, source_h)
        target = round(min(w, h) * IOS_LAUNCH_MARK_FILL)
        ox, oy = (w - target) // 2, (h - target) // 2
        pad_x, pad_y = (side - source_w) // 2, (side - source_h) // 2
        out = bytearray(w * h * 4)
        for y in range(target):
            sy = int((y + 0.5) * side / target) - pad_y
            if not 0 <= sy < source_h:
                continue
            for x in range(target):
                sx = int((x + 0.5) * side / target) - pad_x
                if 0 <= sx < source_w:
                    alpha = self._raw_alpha[(y0 + sy) * width + x0 + sx]
                    pixel = ((oy + y) * w + ox + x) * 4
                    out[pixel : pixel + 4] = bytes((*variant.fg, round(alpha * 255)))
        return encode_rgba_png(w, h, bytes(out))


def build_android_background_xml(variant: IconVariant) -> str:
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- WebCross Pocket adaptive launcher background ({variant.name}), injected at build time. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="7.57"
                android:startY="-5.87"
                android:endX="100.43"
                android:endY="113.87">
                <item android:offset="0" android:color="{variant.bg_from_hex}" />
                <item android:offset="1" android:color="{variant.bg_to_hex}" />
            </gradient>
        </aapt:attr>
    </path>
</vector>
"""


def _build_android_mark_vector_xml(
    icon_svg: Path,
    *,
    viewport: int,
    span: float,
    size_dp: int,
    fill_hex: str,
    comment: str,
) -> str:
    """Transforms `icon.svg` into an Android evenOdd VectorDrawable centred in `viewport`."""
    text = icon_svg.read_text(encoding="utf-8")
    match = re.search(r'd="([^"]+)"', text, re.S)
    if not match:
        raise ValueError(f"Could not locate SVG path data in {icon_svg}")
    tokens = TOKEN_RE.findall(match.group(1))
    xs: list[float] = []
    ys: list[float] = []
    i = 0
    cmd = None
    while i < len(tokens):
        tok = tokens[i]
        if tok in ("M", "L", "C", "Z"):
            cmd = tok
            i += 1
            continue
        if cmd in ("M", "L"):
            xs.append(float(tokens[i]))
            ys.append(float(tokens[i + 1]))
            i += 2
            if cmd == "M":
                cmd = "L"
        elif cmd == "C":
            for k in range(0, 6, 2):
                xs.append(float(tokens[i + k]))
                ys.append(float(tokens[i + k + 1]))
            i += 6
        else:
            raise ValueError(f"Unexpected SVG token {tok}")

    scale = span / max(max(xs) - min(xs), max(ys) - min(ys))
    centre = viewport * 0.5
    tx = centre - ((min(xs) + max(xs)) * 0.5) * scale
    ty = centre - ((min(ys) + max(ys)) * 0.5) * scale

    def fmt(v: float) -> str:
        s = f"{v:.3f}".rstrip("0").rstrip(".")
        return "0" if s in ("", "-0") else s

    out_parts: list[str] = []
    i = 0
    cmd = None
    while i < len(tokens):
        tok = tokens[i]
        if tok in ("M", "L", "C", "Z"):
            cmd = tok
            i += 1
            if cmd == "Z":
                out_parts.append("Z")
            continue
        if cmd in ("M", "L"):
            out_parts.append(f"{cmd}{fmt(float(tokens[i]) * scale + tx)},{fmt(float(tokens[i + 1]) * scale + ty)}")
            i += 2
            if cmd == "M":
                cmd = "L"
        elif cmd == "C":
            coords = [
                f"{fmt(float(tokens[i + k]) * scale + tx)},{fmt(float(tokens[i + k + 1]) * scale + ty)}"
                for k in range(0, 6, 2)
            ]
            out_parts.append("C" + " ".join(coords))
            i += 6

    path_data = "".join(out_parts)
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- {comment} -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="{size_dp}dp"
    android:height="{size_dp}dp"
    android:viewportWidth="{viewport}"
    android:viewportHeight="{viewport}">
    <path
        android:fillColor="{fill_hex}"
        android:fillType="evenOdd"
        android:pathData="{path_data}" />
</vector>
"""


def build_android_monochrome_xml(icon_svg: Path) -> str:
    """Transforms `icon.svg` into Android's 108x108 evenOdd monochrome VectorDrawable."""
    return _build_android_mark_vector_xml(
        icon_svg,
        viewport=108,
        span=64.0,
        size_dp=108,
        fill_hex="#FFFFFFFF",
        comment="WebCross Pocket themed icon (Android 13+): OrbitalMark in 108 grid, injected at build time.",
    )


def build_android_splash_icon_xml(icon_svg: Path, fill_hex: str, mode: str) -> str:
    """Transforms `icon.svg` into a transparent 240dp splash mark (viewport 108, span 64) so Android 12+'s 2/3 mask never clips or adds a black box."""
    return _build_android_mark_vector_xml(
        icon_svg,
        viewport=108,
        span=64.0,
        size_dp=240,
        fill_hex=fill_hex,
        comment=(
            f"WebCross Pocket splash mark ({mode}): transparent 240dp vector in 108 grid "
            "(64dp span inside 72dp mask), injected at build time."
        ),
    )


def build_android_splash_handoff_xml(icon_svg: Path, fill_hex: str, mode: str) -> str:
    """Transforms `icon.svg` into a transparent 160dp handoff mark matching LaunchScreen.kt and WebCrossMotion."""
    return _build_android_mark_vector_xml(
        icon_svg,
        viewport=72,
        span=64.0,
        size_dp=160,
        fill_hex=fill_hex,
        comment=(
            f"WebCross Pocket splash handoff mark ({mode}): transparent 160dp vector in 72 grid "
            "(matches 64/72 scale in LaunchScreen.kt and WebCrossMotion), injected at build time."
        ),
    )


def _strip_json5(text: str) -> str:
    text = re.sub(
        r'("(?:\\.|[^"\\])*")|/\*.*?\*/|//[^\n]*',
        lambda token: token[1] or "",
        text,
        flags=re.S,
    )
    return re.sub(
        r'("(?:\\.|[^"\\])*")|,(\s*[}\]])',
        lambda token: token[1] or token[2],
        text,
    )


def inject_android_icons(stage: Path, renderer: IconRenderer, icon_svg: Path) -> list[dict]:
    """Discovers Android adaptive manifests + all `mipmap-*` densities and injects icons."""
    res_dir = stage / "app" / "android" / "app" / "src" / "main" / "res"
    anydpi_dir = res_dir / "mipmap-anydpi-v26"
    if not anydpi_dir.is_dir():
        raise ValueError(f"Missing Android adaptive icon directory: {anydpi_dir}")

    families: set[str] = set()
    bg_drawables: dict[str, IconVariant] = {}
    mono_drawables: set[str] = set()
    records: list[dict] = []

    for xml_path in sorted(anydpi_dir.glob("*.xml")):
        tree = ET.parse(xml_path)
        root = tree.getroot()
        if root.tag != "adaptive-icon":
            continue
        stem = xml_path.stem
        base_family = stem[:-6] if stem.endswith("_round") else stem
        families.add(base_family)
        variant, recognized = resolve_variant(base_family)

        bg_el = root.find("background")
        if bg_el is not None:
            ref = bg_el.attrib.get(f"{ANDROID_NS}drawable", "")
            if ref.startswith("@drawable/"):
                bg_drawables[ref.split("/", 1)[1]] = variant
        mono_el = root.find("monochrome")
        if mono_el is not None:
            ref = mono_el.attrib.get(f"{ANDROID_NS}drawable", "")
            if ref.startswith("@drawable/"):
                mono_drawables.add(ref.split("/", 1)[1])
        if not recognized:
            records.append({"platform": "android", "warning": f"Unknown variant '{base_family}', fell back to default"})

    if not families:
        raise ValueError("No Android <adaptive-icon> manifests discovered in mipmap-anydpi-v26")

    drawable_dir = res_dir / "drawable"
    for name, variant in sorted(bg_drawables.items()):
        target = drawable_dir / f"{name}.xml"
        if not target.exists():
            raise ValueError(f"Referenced Android icon background drawable missing: {target}")
        target.write_text(build_android_background_xml(variant), encoding="utf-8")
        records.append(
            {"platform": "android", "path": target.relative_to(stage).as_posix(), "role": "vector_bg", "variant": variant.name}
        )

    mono_xml = build_android_monochrome_xml(icon_svg)
    for name in sorted(mono_drawables):
        target = drawable_dir / f"{name}.xml"
        if not target.exists():
            raise ValueError(f"Referenced Android monochrome drawable missing: {target}")
        target.write_text(mono_xml, encoding="utf-8")
        records.append({"platform": "android", "path": target.relative_to(stage).as_posix(), "role": "vector_monochrome"})

    # Plain transparent vectors (no <adaptive-icon>, which forces an opaque black canvas in Android):
    # - `launch_splash_icon.xml` (240dp / viewport 108 / span 64) for Android 12+ system splash 2/3 mask.
    # - `launch_splash_icon_handoff.xml` (160dp / viewport 72 / span 64) for LaunchScreen.kt first frame.
    for qualifier, variant_key, mode in (("drawable", "default", "light"), ("drawable-night", "night", "dark")):
        fg_hex = "#FF{:02X}{:02X}{:02X}".format(*VARIANTS[variant_key].fg)
        splash_dir = res_dir / qualifier
        splash_dir.mkdir(parents=True, exist_ok=True)
        splash_target = splash_dir / "launch_splash_icon.xml"
        splash_target.write_text(build_android_splash_icon_xml(icon_svg, fg_hex, mode), encoding="utf-8")
        records.append(
            {
                "platform": "android",
                "path": splash_target.relative_to(stage).as_posix(),
                "role": "android_launch_mark",
                "variant": variant_key,
            }
        )
        handoff_target = splash_dir / "launch_splash_icon_handoff.xml"
        handoff_target.write_text(build_android_splash_handoff_xml(icon_svg, fg_hex, mode), encoding="utf-8")
        records.append(
            {
                "platform": "android",
                "path": handoff_target.relative_to(stage).as_posix(),
                "role": "android_launch_handoff",
                "variant": variant_key,
            }
        )

    # Discover all density mipmap directories (`mipmap-mdpi`, `mipmap-xxxhdpi`, future `mipmap-xxxxhdpi`, ...).
    png_count = 0
    for density_dir in sorted(res_dir.glob("mipmap-*")):
        if not density_dir.is_dir() or density_dir.name == "mipmap-anydpi-v26":
            continue
        for png_path in sorted(density_dir.glob("*.png")):
            stem = png_path.stem
            matched_family = None
            role = None
            for family in families:
                if stem == family:
                    matched_family, role = family, "solid_tile"
                    break
                if stem == f"{family}_round":
                    matched_family, role = family, "round_tile"
                    break
                if stem == f"{family}_foreground":
                    matched_family, role = family, "adaptive_fg"
                    break
            if matched_family is None or role is None:
                continue
            w, h = read_png_size(png_path)
            variant, _ = resolve_variant(matched_family)
            png_path.write_bytes(renderer.render(role, variant, w, h))
            png_count += 1
            records.append(
                {
                    "platform": "android",
                    "path": png_path.relative_to(stage).as_posix(),
                    "role": role,
                    "variant": variant.name,
                    "size": f"{w}x{h}",
                }
            )

    if png_count == 0:
        raise ValueError("No Android mipmap icon PNGs discovered")
    return records


def _parse_ios_entry_size(set_dir: Path, entry: dict) -> tuple[int, int]:
    filename = entry["filename"]
    target = set_dir / filename
    if target.exists():
        return read_png_size(target)
    size_str = entry.get("size", "")
    match = re.fullmatch(r"(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)", str(size_str))
    if not match:
        raise ValueError(f"Cannot infer iOS icon size for {target}: missing file and size field")
    scale_str = str(entry.get("scale", "1x")).rstrip("x")
    scale = float(scale_str) if scale_str else 1.0
    return int(round(float(match.group(1)) * scale)), int(round(float(match.group(2)) * scale))


def inject_ios_icons(stage: Path, renderer: IconRenderer) -> list[dict]:
    """Discovers iOS app icons and generates the LaunchScreen mark."""
    xcassets = stage / "app" / "ios" / "Runner" / "Assets.xcassets"
    if not xcassets.is_dir():
        raise ValueError(f"Missing iOS Assets.xcassets directory: {xcassets}")

    records: list[dict] = []
    set_dirs = sorted(
        p
        for p in xcassets.rglob("*")
        if p.is_dir() and (p.name.endswith(".appiconset") or (p.name.endswith(".imageset") and p.name.startswith("LaunchIcon")))
    )
    if not set_dirs:
        raise ValueError(f"No iOS AppIcon/LaunchIcon asset sets discovered under {xcassets}")

    for set_dir in set_dirs:
        contents_path = set_dir / "Contents.json"
        if not contents_path.exists():
            continue
        contents = json.loads(contents_path.read_text(encoding="utf-8"))
        variant, recognized = resolve_variant(set_dir.stem)
        if not recognized:
            records.append({"platform": "ios", "warning": f"Unknown variant '{set_dir.stem}', fell back to default"})
        role = "solid_tile"
        for entry in contents.get("images", []):
            filename = entry.get("filename")
            if not filename:
                continue
            w, h = _parse_ios_entry_size(set_dir, entry)
            target = set_dir / filename
            target.write_bytes(renderer.render(role, variant, w, h))
            records.append(
                {
                    "platform": "ios",
                    "path": target.relative_to(stage).as_posix(),
                    "role": role,
                    "variant": variant.name,
                    "size": f"{w}x{h}",
                }
            )
    launch_set = xcassets / "LaunchImage.imageset"
    launch_set.mkdir(exist_ok=True)
    images = []
    for dark in (False, True):
        variant = VARIANTS["night" if dark else "default"]
        appearance = {"appearances": [{"appearance": "luminosity", "value": "dark"}]} if dark else {}
        for scale in (1, 2, 3):
            suffix = "" if scale == 1 else f"@{scale}x"
            filename = f"LaunchImage{'Dark' if dark else ''}{suffix}.png"
            images.append({"filename": filename, "idiom": "universal", "scale": f"{scale}x", **appearance})
            size = IOS_LAUNCH_POINTS * scale
            target = launch_set / filename
            target.write_bytes(renderer.render("ios_launch_mark", variant, size, size))
            records.append(
                {
                    "platform": "ios",
                    "path": target.relative_to(stage).as_posix(),
                    "role": "ios_launch_mark",
                    "variant": variant.name,
                    "size": f"{size}x{size}",
                }
            )
    contents = launch_set / "Contents.json"
    contents.write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    records.append({"platform": "ios", "path": contents.relative_to(stage).as_posix(), "role": "ios_launch_mark"})
    return records


def _find_ohos_media(roots: list[Path], media_name: str, suffix: str) -> list[Path]:
    found: list[Path] = []
    for root in roots:
        res = root / "resources"
        if not res.is_dir():
            continue
        for path in sorted(res.glob(f"*/media/{media_name}{suffix}")):
            if path not in found:
                found.append(path)
    return found


def inject_ohos_icons(stage: Path, renderer: IconRenderer) -> list[dict]:
    """Discovers HarmonyOS app, alternate, and splash icons from `app.json5` & `module.json5`."""
    ohos_root = stage / "app" / "ohos"
    app_scope = ohos_root / "AppScope"
    entry_main = ohos_root / "entry" / "src" / "main"
    app_json5 = app_scope / "app.json5"
    module_json5 = entry_main / "module.json5"
    if not app_json5.exists() or not module_json5.exists():
        raise ValueError("Missing HarmonyOS app.json5 or entry/src/main/module.json5")

    app_cfg = json.loads(_strip_json5(app_json5.read_text(encoding="utf-8")))
    mod_cfg = json.loads(_strip_json5(module_json5.read_text(encoding="utf-8")))

    targets: list[tuple[list[Path], str, str, str]] = []  # (search_roots, media_name, hint_name, kind)

    app_section = app_cfg.get("app", {})
    if isinstance(app_section.get("icon"), str) and app_section["icon"].startswith("$media:"):
        targets.append(([app_scope], app_section["icon"].split(":", 1)[1], "default", "app_icon"))
    for alt in app_section.get("alternateIcons", []):
        icon_ref = alt.get("icon", "")
        if isinstance(icon_ref, str) and icon_ref.startswith("$media:"):
            targets.append(([app_scope], icon_ref.split(":", 1)[1], str(alt.get("name", "")), "app_icon"))

    for ability in mod_cfg.get("module", {}).get("abilities", []):
        icon_ref = ability.get("icon", "")
        if isinstance(icon_ref, str) and icon_ref.startswith("$media:"):
            targets.append(([entry_main, app_scope], icon_ref.split(":", 1)[1], "default", "app_icon"))
        start_ref = ability.get("startWindowIcon", "")
        if isinstance(start_ref, str) and start_ref.startswith("$media:"):
            targets.append(([entry_main, app_scope], start_ref.split(":", 1)[1], "default", "splash_icon"))

    written: set[Path] = set()
    records: list[dict] = []

    def write_png(path: Path, role: str, variant: IconVariant) -> None:
        if path in written:
            return
        written.add(path)
        w, h = read_png_size(path)
        path.write_bytes(renderer.render(role, variant, w, h))
        records.append(
            {
                "platform": "ohos",
                "path": path.relative_to(stage).as_posix(),
                "role": role,
                "variant": variant.name,
                "size": f"{w}x{h}",
            }
        )

    for roots, media_name, hint, kind in targets:
        variant, _ = resolve_variant(hint or media_name)
        layered_jsons = _find_ohos_media(roots, media_name, ".json")
        if layered_jsons:
            for jpath in layered_jsons:
                data = json.loads(_strip_json5(jpath.read_text(encoding="utf-8")))
                layered = data.get("layered-image", {})
                bg_ref = layered.get("background", "")
                fg_ref = layered.get("foreground", "")
                local_root = jpath.parents[3]  # .../resources/<qual>/media/<file> -> module root
                if isinstance(bg_ref, str) and bg_ref.startswith("$media:"):
                    for png in _find_ohos_media([local_root], bg_ref.split(":", 1)[1], ".png"):
                        write_png(png, "adaptive_bg", variant)
                if isinstance(fg_ref, str) and fg_ref.startswith("$media:"):
                    for png in _find_ohos_media([local_root], fg_ref.split(":", 1)[1], ".png"):
                        write_png(png, "adaptive_fg", variant)
            continue

        pngs = _find_ohos_media(roots, media_name, ".png")
        role = "splash_badge" if kind == "splash_icon" else "solid_tile"
        for png in pngs:
            write_png(png, role, variant)

    # Also refresh legacy fallback `entry/src/main/resources/*/media/icon.png` if present.
    for png in _find_ohos_media([entry_main], "icon", ".png"):
        write_png(png, "solid_tile", VARIANTS["default"])

    if not records:
        raise ValueError("No HarmonyOS icon targets discovered")
    return records


def inject_all_icons(stage: Path, assets_dir: Path) -> list[dict]:
    master_png = assets_dir / "icon.png"
    icon_svg = assets_dir / "icon.svg"
    if not master_png.exists() or not icon_svg.exists():
        raise ValueError(f"Missing WebCross brand icon assets in {assets_dir}")
    renderer = IconRenderer(master_png)
    records: list[dict] = []
    records.extend(inject_android_icons(stage, renderer, icon_svg))
    records.extend(inject_ios_icons(stage, renderer))
    records.extend(inject_ohos_icons(stage, renderer))
    return records
