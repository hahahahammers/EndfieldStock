# EndfieldStock 1.0

这是《明日方舟：终末地》的非官方 Rainmeter 库存估算工具。实际产线、余额和交易结果以游戏为准。

## 构建和测试

在单独的源码目录中运行，避免在已安装的皮肤目录下构建。需要 Windows、Node.js、Windows PowerShell 以及 Rainmeter 5.0.3 或更高版本。无需 npm install。

1. 运行 `node build.cjs` 在 package 目录生成皮肤。
2. 运行 `node verify.cjs` 做回归测试。测试默认使用 Program Files 目录下的 Rainmeter。每次在源码目录创建独立的 EndfieldStock-随机后缀 测试目录，使用模拟截图并禁用真实通知，不使用玩家的剪贴板。目录保留测试日志用于排错。
3. 在 PowerShell 运行 `.\release.ps1` 重新构建并打包。默认输出到 dist 目录，不覆盖已有同名文件。可用 -OutputFolder 指定新的空目录。发给玩家的是 rmskin 或免安装 ZIP。源码包供维护者使用。

## 代码位置

- build.cjs 负责界面、版本、合并 Lua 模块与检查物资表。Items.tsv 每行依次为名称、类别、拼音、首字母和别名。图标按行号对应 art/1.webp 等文件，0.png 是自定义物资图标。调整顺序必须同步调整图标。
- Prices.tsv 记录地区和基础单价。W 表示武陵，V 表示四号谷地。录入基础价格时不含干员加成。
- Stock.lua 管理首页、存档、估算、搜索和首次使用说明。Records.lua 管理校准历史及实测值。Panels.lua 管理历史页面。Notify.lua 和 Notify.ps1 负责提醒。Scan.lua、Clipboard.ps1 和 RowScan.cs 负责截图导入。
- 运行时会用 Windows PowerShell 加载本地脚本。运行环境需允许这些脚本运行，截图还需要 Windows 简体中文 OCR。请勿为使用本工具关闭系统安全策略。
- 只修改源码，构建后的 Stock.ini 和 @Resources/Stock.lua 每次都会重新生成。打包采用文件清单，不打包 StateA.tsv、StateB.tsv、StockWelcome.txt、偏好、临时文件及测试记录。

## 本次维护

- 首次使用说明只在点击确认后记录。存档继续使用 EF3，读取 EF1 和 EF2。仅剩一个有效副本时写另一个槽，遇到无法解析的双份存档或更高版本则保护库存文件。
- OCR 仅识别文字。同名瓶罐分行保留、默认不选，需按游戏中实际内容物手工核对。同一区域下不允许同时提交两条同名记录。
- 搜索和 OCR 使用同一份物资表。每批导入按地区建立名称索引，主页各面板共用显隐逻辑。
- 第三方素材来源和拼音数据许可见 NOTICE.txt。
