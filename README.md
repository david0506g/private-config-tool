# 项目敏感配置

macOS 原生 SwiftUI 工具：把一个项目的本地参数、签名材料导出为**未加密 ZIP 配置包**，导入前可预览、勾选、编辑，证书按需安装。

不依赖 Python，不把导出内容加密封闭，文件夹可以直接打开检查。

## 功能

- 导出项目敏感/本地参数文件，保留项目内相对路径；
- 只生成一个正常 ZIP；解压后是保留项目相对路径的文件夹，便于手动查看、传输；
- 导入前预览文件列表、大小、SHA-256 校验状态；
- 支持勾选/取消、修改相对路径、编辑文本内容；
- 导入前自动备份到 `~/.private-config-backups`；
- `.p12/.pfx` 证书文件名含 `developer` 时，若钥匙串中没有对应身份，提示密码并安装；
- 项目可选用 `.private-config.json` 描述要导出的文件；没有时自动发现常见敏感文件；
- 内置「导出 Mac 证书」按钮，可独立把登录钥匙串中的代码签名身份导出为带密码的 `.p12`，不需要先选择项目。

## 下载

- [GitHub Releases v1.4](https://github.com/david0506g/private-config-tool/releases/tag/v1.4) · [Gitee Releases v1.4](https://gitee.com/david0506/private-config-tool/releases/tag/v1.4)
- 发布包已用 Developer ID 签名，并完成 Apple 公证和装订。

## 构建

```bash
./build-private-config.sh
open PrivateConfigTool.app
```

正式发布构建：

```bash
NOTARY_PROFILE=tvguard-notary ./build-private-config.sh
```

脚本会自动查找 `Developer ID Application` 身份，签名后提交 Apple 公证，
成功后自动 `stapler` 装订；没有签名身份时退回 ad-hoc 本地构建。

产物：

```text
PrivateConfigTool.app
PrivateConfigTool.zip
```

正式发布包使用 Developer ID + 公证；本地无签名身份时才会使用 ad-hoc。

## 使用

导出：

1. 选择项目文件夹；
2. 检查列表，必要时添加文件或编辑；
3. 点“导出配置包”；
4. ZIP 结构：

```text
<项目名>-private-<时间>.zip
└── <项目名>-private-<时间>/
    manifest.json
    files/<项目内相对路径>
```

解压后即可看到文件夹和里面的文件。

导入：

1. 选择导出的文件夹或 ZIP；
2. 预览列表，取消不需要的文件；
3. 编辑文本或相对路径；
4. 选择目标项目文件夹，点“应用导入”。

## 不会被自动导出的内容

工具只处理项目目录里的文件，不会读取钥匙串或云控制台：

- 项目配置包不会自动包含钥匙串证书；可用标题栏的「导出 Mac 证书」按钮单独导出，或手动导出 `.p12` 并放到 `private/certs/`；
- 公证 profile、Apple ID 和 app-specific password 不是证书文件，需要单独保存并重建；
- 微信云托管的环境变量（`MYSQL_URL`、`WX_SECRET` 等）不在项目文件里，需要单独存到密码管理器；
- Gitee token 不建议保存到归档里。

因此“项目文件扫描全了”不等于“整台电脑的迁移材料全了”。如果目标是换 Mac 后继续签名和公证，请额外备份 Apple `.p12`、公证凭据和云环境变量。

## 独立导出 Mac 开发者证书

点 App 标题栏右侧「导出 Mac 证书」：

- 不需要选择项目；
- 列出登录钥匙串中的代码签名身份；
- 选择保存位置后，由系统弹窗设置 `.p12` 保护密码；
- 导出的 `.p12` 包含私钥，请把密码单独保存。

公证 profile 和 app-specific password 不包含在 `.p12` 中。

## 证书

Apple 的 PKCS#12 放在项目：

```text
private/certs/DeveloperID.p12
```

导入时按 `security find-identity -v -p codesigning` 判断是否存在；不存在才提示密码并执行 `security import`。公证 profile 不是证书文件，需要在目标机器单独重建。

## 项目文件清单

参见 [.private-config.example.json](.private-config.example.json)，或：

```json
{
  "include": ["local.properties", "config.local.js", "private/**/*"],
  "exclude": ["private/**/*.md"]
}
```

## 说明

- 导出内容**不加密**，请自行放在安全位置；
- 导入前会备份现有文件，但仍建议在 git 干净状态操作；
- 本项目只处理文件内容和证书安装，不修改项目的业务代码。

## License

MIT
