# 九号只读寄存器扫描（iOS）

基于 RideCurrentCore 的 Ninebot Encryption2 协议（5B 握手 → 5C 配对 / 缓存密钥 → 5D 认证），只做寄存器只读扫描。

- 只发送 `cmd 0x01` 读寄存器帧（`5A A5 01 3E <板号> 01 <寄存器> 02`），不提供写参数、写 Flash 的功能。
- 支持选择板号与 `0x00–0xFF` 寄存器范围，显示命中值 `0xXXXX (十进制)`，可一键复制结果。
- 首次连接需要在车辆上按键确认配对；配对密钥按 SN 缓存到本机 `UserDefaults`，可在断开状态清除后重新配对。
- GitHub Actions 云编译产出未签名 IPA，可在 iPhone 自签安装。

构建产物：`NinebotRegScanner-1.0.0-unsigned.ipa`
