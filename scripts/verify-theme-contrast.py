#!/usr/bin/env python3
"""静态校验主题 JSON 的 WCAG 文本对比度；不能替代 iOS trait 实测。"""

import argparse
import json
import re
import sys
from pathlib import Path


LEGACY = ('warmPaper', 'nightInkGold', 'editorial', 'systemClear')
MODES = ('light', 'dark')
PAIRS = tuple(pair.split('/') for pair in (
    'ink/bg ink2/bg ink3/bg accent/bg onClay/clay ink/readingHighlight '
    'ink3/surface2 accent/accentSoft onInk/ink ink2/surface ink3/surface '
    'heroInk/hero ink2/hero accent/hero onMarker/marker'
).split())
MIN_RATIO = 4.5


def object_at(value, name):
    if not isinstance(value, dict):
        raise ValueError(f'{name} 应为 JSON 对象')
    return value


def adapt(document):
    """v5 结构确定后，在此归一化为四方向 → light/dark → token，以及全局别名。"""
    root = object_at(document, '根节点')
    themes = object_at(root.get('themes'), 'themes')
    meta = object_at(root.get('AppThemeDirection', {}), 'AppThemeDirection')
    names = meta.get('rawValues', list(LEGACY))
    if not (isinstance(names, list) and len(names) == 4
            and all(isinstance(n, str) and n for n in names) and len(set(names)) == 4):
        raise ValueError('rawValues 应声明四个不同的方向')
    if set(names) != set(themes):
        raise ValueError(f'方向不匹配：期望 {names}，实际 {list(themes)}')
    return names, themes, object_at(root.get('aliases', {}), 'aliases')


def rgba(name, colors, aliases):
    seen = set()
    while name not in colors:
        if name in seen:
            raise ValueError(f'别名循环：{name}')
        seen.add(name)
        if name not in aliases:
            raise ValueError(f'缺少 token：{name}')
        target = aliases[name]
        if not isinstance(target, str) or not target:
            raise ValueError(f'别名目标无效：{name}')
        name = target
    value = colors[name]
    if not isinstance(value, str) or not re.fullmatch(r'#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?', value):
        raise ValueError(f'{name}={value!r} 不是静态 sRGB 色；系统语义色需 iOS 解析')
    hex8 = value[1:] if len(value) == 9 else value[1:] + 'ff'
    return tuple(int(hex8[i:i + 2], 16) / 255 for i in (0, 2, 4, 6))


def luminance(rgb):
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    return sum(w * c for w, c in zip((0.2126, 0.7152, 0.0722), linear))


def contrast(fg, bg):
    if bg[3] != 1:
        raise ValueError('背景非不透明，无法确定实际底色')
    visible = [fg[i] * fg[3] + bg[i] * (1 - fg[3]) for i in range(3)]
    low, high = sorted((luminance(visible), luminance(bg[:3])))
    return (high + 0.05) / (low + 0.05)


def verify(document):
    names, themes, aliases = adapt(document)
    passed = failed = unresolved = 0
    for name in names:
        theme = object_at(themes[name], name)
        for mode in MODES:
            colors = object_at(theme.get(mode), f'{name}.{mode}')
            for fg, bg in PAIRS:
                label = f'{name}.{mode} {fg}/{bg}'
                try:
                    ratio = contrast(rgba(fg, colors, aliases), rgba(bg, colors, aliases))
                except ValueError as exc:
                    print(f'未验证 {label}: {exc}')
                    unresolved += 1
                    continue
                ok = ratio >= MIN_RATIO
                passed += ok
                failed += not ok
                print(f'{"通过" if ok else "不足"} {label}: {ratio:.4f}:1')
    print(f'静态校验（阈值 {MIN_RATIO}:1）：通过 {passed}，不足 {failed}，未验证 {unresolved}。')
    return int(bool(failed or unresolved))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('tokens', type=Path, help='主题 token JSON 路径')
    args = parser.parse_args()
    try:
        return verify(json.loads(args.tokens.read_text(encoding='utf-8-sig')))
    except (OSError, ValueError) as exc:
        print(f'输入错误：{exc}', file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
