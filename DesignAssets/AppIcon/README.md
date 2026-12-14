# 橘猫日历应用图标

2026-09-01 用户确认采用「简洁微层次 + 奶油白嘴套、白爪尖」融合版。

- `approved-preview.png`：用户确认的原始生成图，原样保存。
- `app-icon-master.png`：1024×1024、sRGB、透明圆角外区域的应用图标母版。
- 应用资源：`MiniCalendar/Resources/Assets.xcassets/AppIcon.appiconset/` 中的全部 10 个规格，实际像素范围 16–1024。
- `output/` 仅用于临时构建和交付，不长期保存图标导出物；需要时可由项目资源重新导出。
- 菜单栏动态日期图标不受本次替换影响；图标内的 31 是固定品牌图形，不是动态日期。

生成使用内置 imagegen 工具，未使用 CLI/API 回退。原始生成文件为 `exec-b2c51437-28a3-400d-a95c-ff0690cc41ae.png`。两次背景提取尝试均未产生真正的透明通道，未用于应用。最终直接由用户确认的原图导出，使用标准圆角蒙版去掉预览外背景，保留猫咪、日历、数字和内部颜色。

验证：全部 10 个 PNG 的像素尺寸和透明通道正确；32/256px 预览及编译后 ICNS 已检查；应用内 Assets.car 含全部 10 个规格；Release 构建与应用签名完整性检查通过。独立 ICNS 由这些原始 PNG 直接封装，并经系统工具解码验证。未改动应用功能代码。

## 重新导出

在项目根目录运行：

```sh
swift -module-cache-path .build/icon-update/module-cache scripts/export_app_icon.swift
```

## 最终原图生成提示词

Use case: precise-object-edit / refined app icon design.
Create ONE ideal refined Orange Cat Calendar app icon by making a carefully restrained edit of reference image 1.
Input roles: Image 1 (F, simple cat with calendar) is the PRIMARY EDIT TARGET: preserve its exact overall layout, quiet near-flat graphic style, crisp smooth silhouettes, warm orange palette, generous margins, proportions, rounded-square white tile, large centered orange numeral "31", lack of binding rings, and subtle short shadows. Image 2 (B, plush-looking cat) is ONLY a supporting reference for the cream muzzle patch and cream paw tips; do NOT transfer its 3D soft-toy style, thick rendering, fur texture, whiskers, eye highlights, toe lines, side stripes, binding loops, thick calendar or heavy shadows.
Make these limited improvements to IMAGE 1:
1. Add a small tasteful cream-white muzzle patch around the little nose and smiling mouth, in the lower center of the orange face. It should be a simple softly rounded dome/oval shape, about 28–32% of the head width, not a large beard or inflated protruding muzzle. Keep the same two small solid dark brown eyes and the tiny friendly brown nose and mouth, no eye shine.
2. Add cream-white tips to the lower 35% of each of the two simple oval orange paws resting on the calendar. Each paw remains one simple smooth oval with a softly curved two-color boundary. No toe marks, fingers, outlines, fur, or creases.
3. Keep the three short simple tabby forehead marks, softened slightly in contrast. Keep the cheeks otherwise entirely clear. No whiskers.
The visual result should combine F's understated precise graphic design with B's warmth and recognizable orange-and-white cat personality. 90% flat clean shapes, 10% subtle depth, not a children's toy or painted illustration. Very subtle single-plane shadows only under the white calendar and paws, no thick bevels. Calendar remains one simple ivory rounded rectangle with "31" in large bold rounded orange type, no header band, rings, folds or outlines. Crisp small-size readability.
Single square standalone icon preview, 1024x1024. Solid opaque very pale warm-gray outer canvas and softly rounded white square tile with equal margins and a smooth clean boundary. No transparency, checkerboard, ragged edges, scenery, extra items, alternative icons, mockup board, captions, watermark, wordmark or text other than 31. Polished and balanced, native-looking minimalist desktop utility identity. Preserve IMAGE 1 rather than redesigning the composition.
