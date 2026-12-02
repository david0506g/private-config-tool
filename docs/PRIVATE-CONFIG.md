# 项目敏感配置导入导出（macOS 原生）

源码：[macos/PrivateConfigTool/PrivateConfigTool.swift](../PrivateConfigTool/PrivateConfigTool.swift)  
构建脚本：[macos/build-private-config.sh](../build-private-config.sh)  
项目文件清单：[.private-config.json](../.private-config.example.json)

这是一个 SwiftUI 原生 App，不依赖 Python。

## 构建和启动

```bash
./build-private-config.sh
open PrivateConfigTool.app
```

产物：

```text
PrivateConfigTool.app
macos/PrivateConfigTool.zip
```

发布包使用 Developer ID 签名并完成 Apple 公证/装订；本地无签名身份时才会使用 ad-hoc。

## 导出

1. 选择项目文件夹；
2. 自动扫描本地参数文件，列表可直接勾选/取消；
3. 可“添加文件”、编辑文本内容或修改项目内相对路径；
4. 点“导出配置包”；
5. 生成一个正常 ZIP：

```text
<项目名>-private-<时间>.zip
└── <项目名>-private-<时间>/
    manifest.json
    files/<原项目相对路径>
```

**导出内容不加密**；ZIP 解压后保留原始文件夹和内容，方便手动查看和处理。请放在安全位置。

## 导入

1. 选择归档文件夹或 ZIP；
2. 先显示预览列表：相对路径、大小、SHA-256 校验状态；
3. 可以取消选择、编辑文本内容、修改目标相对路径；
4. 选择目标项目文件夹后点“应用导入”；
5. 原文件备份到 `~/.private-config-backups/<项目名>-<时间>/`，再按相对路径覆盖。

## 不会被自动导出的内容

工具只处理项目目录里的文件，不会读取钥匙串或云控制台：

- 可以用 App 标题栏右侧的「导出 Mac 证书」按钮单独导出钥匙串中的代码签名身份；也可以手动导出 `.p12` 并放到 `private/certs/`；
- 公证 profile、Apple ID 和 app-specific password 不是证书文件，需要单独保存并重建；
- 微信云托管的环境变量（`MYSQL_URL`、`WX_SECRET` 等）不在项目文件里，需要单独存到密码管理器；
- Gitee token 不建议保存到归档里。

因此“项目文件扫描全了”不等于“整台电脑的迁移材料全了”。如果目标是换 Mac 后继续签名和公证，请额外备份 Apple `.p12`、公证凭据和云环境变量。

## 证书

把 Apple 的 PKCS#12 放进：

```text
private/certs/DeveloperID.p12
```

导入到 macOS 时，App 会：

- 执行 `security find-identity -v -p codesigning`；
- 文件名含 `developer` 的按 `Developer ID Application` 检查；
- 不存在时提示 `.p12` 密码，并 `security import` 到登录钥匙串。

Android keystore（`.jks`）只是复制回项目，不安装到系统。

公证 profile 不是证书文件；新机器仍需要：

```bash
xcrun notarytool store-credentials "your-notary-profile" \
  --apple-id "<apple-id>" --team-id "YOUR_TEAM_ID"
```

## 文件选择

优先读取项目根目录的 `.private-config.json`：

```json
{
  "include": ["local.properties", "config.local.js", "private/**/*"],
  "exclude": ["private/**/*.md"]
}
```

没有配置文件时自动发现 `.env*`、`local.properties`、`config.local.*`、`private/`、`*.p12`、`*.jks` 等；自动跳过 `node_modules`、`build`、`dist`、`.git`、`android/tools` 等目录。

其他项目可以直接选择项目文件夹，或添加自己的 `.private-config.json`。
