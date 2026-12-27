# stock_chart_flutter 使用示例

[English](README.md) · **简体中文** · [项目介绍](../README.zh-CN.md)

请在 `example/` 目录中运行以下命令。

## 网页和桌面端

```sh
flutter pub get
flutter run
```

应用启动时默认显示简体中文，输入 `sz000001` 等证券代码后加载行情。要在 Chrome 中预览，请运行 `flutter run -d chrome`，在浏览器打开的地址后添加下表中的查询参数。

`locale` 同时设置搜索控件和图表的语言。完整的 27 种选项见[语言参数表](../README.zh-CN.md#支持的语言)。也可以使用 `fi-FI`、`cs-CZ`、`el-GR` 等地区标签。`nb` 和 `no` 都对应书面挪威语。

| 预览内容 | 查询参数 |
| --- | --- |
| 简体中文完整行情页 | `?symbol=sz000001` |
| 英文完整行情页 | `?symbol=sz000001&locale=en` |
| 带报价栏的繁体中文嵌入式图表 | `?symbol=sz000001&embedded=1&showQuoteHeader=1&locale=zh-Hant` |
| 从右向左排列的希伯来语菜单 | `?symbol=sz000001&locale=he-IL` |
| 从右向左排列的阿拉伯语菜单 | `?symbol=sz000001&locale=ar-SA` |

## 手机端

```sh
flutter pub get
flutter run -t lib/phone_comparison.dart
```

点击品种选择器下方的地球图标，或横向滑动语言栏，即可切换语言。当前证券和图表周期会保留。点击 **切换品种** 更换证券时，应用会沿用当前语言。证券名称和代码按数据源原文显示。

点击报价栏可查看详情。如需同时隐藏报价栏和下方分隔线，在启动命令后加上 `--dart-define=SHOW_QUOTE_HEADER=false`。

部分行情需要联网，数据可能延迟或暂时不可用。构建前可以运行 `dart tool/prepare_overseas.dart`，为部分境外品种保存本地回放数据。代码仓库和发布包均不包含这些生成的行情文件。
