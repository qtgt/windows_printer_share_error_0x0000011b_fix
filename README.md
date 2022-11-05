# windows_printer_share_error_0x0000011b_fix

共享打印机连不上，报 0x0000011b，这事我折腾了一下午。网上教程太散了，就把检查项和改注册表的步骤写成了个脚本，顺便把自己踩的坑记下来。

## 先说结论

这个错一般不是打印机坏了，也不是驱动的问题。2021 年 9 月微软发更新修 CVE-2021-1678 的时候，把共享打印机的验证级别调高了。共享打印机的那台电脑（主机）要求加密验证，连过去的电脑满足不了，就报 0x0000011b。

我最后是怎么好的：把主机上那个验证关掉（`RpcAuthnLevelPrivacyEnabled` 改成 0），重启一下 Print Spooler，再去另一台电脑重新添加打印机。不过这等于把微软加的那层防护关掉了，所以只建议在家里或者信得过的局域网这么干，弄好之后最好改回去。

## 几个报错的意思

- 0x0000011b：连共享打印机时报，最常见。主机和客户机更新不一致也会出。
- 0x00000709：设默认打印机或者连共享打印机时报，Win11 上比较多。先把“让 Windows 管理默认打印机”关掉试试。
- 0x00000bc4：Win11 22H2 添加网络打印机时报。22H2 默认改用 RPC over TCP，主机防火墙挡住 135 端口或者 49152-65535 端口就会这样，或者对方系统太旧。

## 脚本怎么用

只检查，不改任何东西：

```
powershell -ExecutionPolicy Bypass -File .\fix-printer.ps1
```

在共享打印机的那台电脑上，用管理员身份运行，改注册表：

```
powershell -ExecutionPolicy Bypass -File .\fix-printer.ps1 -Fix
```

它会先把原来的值备份到 `%TEMP%\printer-fix-backup\printer-backup.json`，然后把 `RpcAuthnLevelPrivacyEnabled` 改成 0；如果是 Win11 22H2 及以上，还会加一个 `RpcUseNamedPipeProtocol = 1`，最后重启 Print Spooler。

只读检查那里后来顺手加了一项 `LegacyDefaultPrinterMode`，就是“让 Windows 管理默认打印机”那个开关（1 表示关掉了）。报 0x00000709 的时候先看它：没关的话到“设置 → 蓝牙和其他设备 → 打印机和扫描仪”里把“让 Windows 管理我的默认打印机”关掉试试，脚本这里只看不改。

改回去：

```
powershell -ExecutionPolicy Bypass -File .\fix-printer.ps1 -Restore
```

## 我踩过的坑

- 改错电脑了。报错的是连不上的那台，要改的是共享打印机的那台主机。
- 改完没重启 Print Spooler，以为没用。
- 两台电脑一台更新了一台没更新，也一直连不上，都更到最新省事。
- 打印机要是自带网口，直接按 IP 地址添加，不走共享，根本没后面这些事。
- `-Restore` 只能还原脚本改的那两个值，别的乱改的注册表它管不了。

## 测过什么

只在 Windows 10 21H2、Windows 10 22H2 和 Windows 11 22H2 上试过，别的版本没测。脚本里判断 22H2 用的是 build 号 22621，更老的 Win10 不会加那个 RPC 的值。

## 参考

- 微软 KB4599464（Print Spooler 安全更新说明，里面提到了 `RpcAuthnLevelPrivacyEnabled`）
- CVE-2021-1678 的公开说明
