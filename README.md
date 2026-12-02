# 项目敏感配置

macOS 原生 SwiftUI 工具：把一个项目的本地参数、签名材料导出为**未加密文件夹 + ZIP**，导入前可预览、勾选、编辑，证书按需安装。

不依赖 Python，不把导出内容加密封闭，文件夹可以直接打开检查。

## 功能

- 导出项目敏感/本地参数文件，保留项目内相对路径；
- 同时生成明文文件夹和 ZIP，便于手动查看、传输；
- 导入前预览文件列表、大小、SHA-256 校验状态；
- 支持勾选/取消、修改相对路径、编辑文本内容；
- 导入前自动备份到 `~/.private-config-backups`；
- `.p12/.pfx` 证书文件名含 `developer` 时，若钥匙串中没有对应身份，提示密码并安装；
- 项目可选用 `.private-config.json` 描述要导出的文件；没有时自动发现常见敏感文件。

## 构建

```bash
./build-private-config.sh
open PrivateConfigTool.app
```

产物：

```text
PrivateConfigTool.app
PrivateConfigTool.zip
```

App 使用 ad-hoc 签名，适合本机/可信传输使用。

## 使用

导出：

1. 选择项目文件夹；
2. 检查列表，必要时添加文件或编辑；
3. 点“导出文件夹 + ZIP”；
4. 目录结构：

```text
<项目名>-private-<时间>/
  manifest.json
  files/<项目内相对路径>
<项目名>-private-<时间>.zip
```

导入：

1. 选择导出的文件夹或 ZIP；
2. 预览列表，取消不需要的文件；
3. 编辑文本或相对路径；
4. 选择目标项目文件夹，点“应用导入”。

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
