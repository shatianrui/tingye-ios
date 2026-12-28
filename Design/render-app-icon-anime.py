#!/usr/bin/env python3
"""安装 v37 独立主体 App 图标（1024x1024，RGB 无 alpha）。

四套基础主题共用重新设计的「耳机小听」原图标；其余八套既有精品／漫画主题
分别使用情书、钥匙、河桥、睡猫、火箭钢笔、星杖、放大镜、黑胶音响。
此前四套法式漫画贴纸图标保留原资源，不由本脚本覆盖。

用法: python3 Design/render-app-icon-anime.py
设计母版与预览: Design/v37-distinct-icons/
"""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Design" / "v37-distinct-icons" / "png"
ASSETS = ROOT / "Tingye" / "Resources" / "Assets.xcassets"

ICONS = {
    "paperEdit": "AppIcon-PaperEdit",
    "distantPeaks": "AppIcon-DistantPeaks",
    "swissGrid": "AppIcon-SwissGrid",
    "soundField": "AppIcon-SoundField",
    "mangaShonen": "AppIcon-MangaShonen",
    "mangaShojo": "AppIcon-MangaShojo",
    "mangaNoir": "AppIcon-MangaNoir",
    "mangaPop": "AppIcon-MangaPop",
}
FRENCH_ICONS = (
    "AppIcon-ParisLove",
    "AppIcon-LeftBankCafe",
    "AppIcon-SeineNight",
    "AppIcon-ProvenceHoliday",
)


def install(source: Path, destination: Path) -> None:
    with Image.open(source) as image:
        if image.size != (1024, 1024):
            raise ValueError(f"{source}: expected 1024x1024, got {image.size}")
        # App Store icons must be opaque RGB, including the primary tinted variant.
        rgb = image.convert("RGB")
        rgb.save(destination, format="PNG", optimize=True)
    with Image.open(destination) as check:
        if check.size != (1024, 1024) or check.mode != "RGB":
            raise ValueError(f"{destination}: invalid exported icon")


def main() -> None:
    for source_name, icon_name in ICONS.items():
        destination = ASSETS / f"{icon_name}.appiconset" / f"{icon_name}.png"
        install(SOURCE / f"{source_name}.png", destination)
        print(f"INSTALLED {icon_name}")

    original = SOURCE / "original.png"
    for filename in ("AppIcon.png", "AppIcon-dark.png", "AppIcon-tinted.png"):
        install(original, ASSETS / "AppIcon.appiconset" / filename)
        print(f"INSTALLED primary {filename}")

    # Verify the four earlier French editions without replacing their artwork.
    for icon_name in FRENCH_ICONS:
        icon = ASSETS / f"{icon_name}.appiconset" / f"{icon_name}.png"
        with Image.open(icon) as image:
            if image.size != (1024, 1024) or image.mode != "RGB":
                raise ValueError(f"{icon}: expected 1024x1024 RGB")
        print(f"VERIFIED preserved {icon_name}")


if __name__ == "__main__":
    main()
