# 物理做题本刷题 App（Flutter / Android）

基于本仓库的 LaTeX 题库与详细解答生成的跨平台 Flutter 刷题应用（优先打包 Android APK）。

## 目录结构

```text
app/
├── pubspec.yaml                       # Flutter 依赖与资源声明
├── tools/
│   └── convert_book.py                # LaTeX → JSON + TikZ → SVG 转换脚本
├── assets/
│   ├── data/
│   │   ├── books_index.json           # 书架索引
│   │   └── landau_mechanics.json      # 朗道《力学》96 题（已生成）
│   ├── figures/
│   │   └── landau_mechanics/*.svg     # 23 幅 TikZ 矢量 SVG（--no-fonts，共 924 KB）
│   └── web/                           # （可选）存放离线 KaTeX 资源
└── lib/
    ├── main.dart                      # 入口与 Material 3 浅/深色主题
    ├── models/book.dart               # 数据模型
    ├── services/
    │   ├── book_repository.dart       # 读取 JSON 与内嵌 SVG
    │   └── progress_store.dart        # 本地持久化（刷题状态/收藏/笔记）
    ├── screens/
    │   ├── home_screen.dart           # 书架与进度概览
    │   ├── book_detail_screen.dart    # 章节展开、搜索与状态筛选
    │   └── problem_screen.dart        # 刷题页（公式、题图、折叠解答、草稿纸）
    └── widgets/
        ├── tex_webview.dart           # WebView + KaTeX 公式与 SVG 渲染
        └── scratchpad_sheet.dart      # 内置手写草稿纸（撤销/清空/多色/橡皮）
```

## 已导入书目

| 书目 | 章节 | 题数 | 解答 | 矢量题图 |
| --- | --- | --- | --- | --- |
| 朗道《力学》（第五版） | 7 章 | 96 题 | 96 题 | 23 幅 SVG（0 失败） |

## 转换更多做题本

只需运行 `app/tools/convert_book.py` 即可继续接入 `高显经典力学做题本`、`舒幼生力学_做题本` 等：

```powershell
python app/tools/convert_book.py `
  --book-dir "d:\Work\Problem-Solving-Book-solution\高显经典力学做题本" `
  --book-id "gao_classical_mechanics" `
  --title "高显《经典力学》" `
  --author "高显" `
  --subtitle "第 1–17 章 · 例题与习题详细解答"
```

导入新书后，在 `app/pubspec.yaml` 的 `flutter.assets` 下补一行对应的 `assets/figures/<book_id>/` 即可。

## 构建 Android APK（首次环境配置）

本机目前**尚未安装 Flutter SDK 与 Android SDK**，按以下步骤安装一次即可编译 APK：

1. **安装 Flutter SDK**：下载 Windows 版 Flutter SDK 并解压到如 `D:\src\flutter`，将 `D:\src\flutter\bin` 加入系统 `PATH`。
2. **安装 Android Studio / Android SDK**：安装 Android Studio，在 SDK Manager 中勾选 Android SDK Command-line Tools 与对应 API Platform，设置 `ANDROID_HOME`。
3. **补全 Android 平台工程并打包**：
   ```powershell
   cd d:\Work\Problem-Solving-Book-solution\app
   flutter create --platforms=android .
   flutter pub get
   flutter build apk --release
   ```
   产出 APK 位于 `build\app\outputs\flutter-apk\app-release.apk`。

## 后续可选升级

- **KaTeX 完全离线**：当前 `tex_webview.dart` 默认引用 jsDelivr CDN 的 KaTeX 0.16.11（需要联网首次加载）。如需彻底离线，可将 `katex.min.css`、`katex.min.js`、`auto-render.min.js` 和 `fonts/` 放入 `assets/web/katex/` 并改为本地引用。
- **草稿纸按题保存**：当前草稿纸支持单题会话内涂写，后续可序列化为 JSON 随题持久化。
- **间隔重复复习（FSRS / SM-2）**：基于 `progress_store.dart` 增加复习时间戳与今日复习队列。
