# 雪隐 · Snowveil

适用于 Android ARM64 的 KernelSU 广告过滤模块，通过系统 hosts 拦截广告域名。

从 [Releases](https://github.com/LaranjaPeixe/Snowveil/releases/latest) 下载 `-arm64.zip`，在 KernelSU 管理器中选择「模块 → 从本地安装」。

- 内置[秋风广告规则](https://github.com/TG-Twilight/AWAvenue-Ads-Rule)，可单独开启追踪、推送与云控拦截。
- 支持白名单、自定义拦截、域名查询和定期更新。
- WebUI 支持飘雪和积雪。雪花数字统计本轮拦截的 TCP / UDP 数据包，点按即可刷新。

<img src="docs/snowveil.webp" width="268" alt="雪隐 WebUI，显示过滤状态、雪花计数、订阅和域名管理">

## 构建

在 ARM64 Android 的 Termux 中运行，产物位于 `dist/`。

```sh
pkg install clang binutils python
sh build.sh
```

[GPL-3.0](LICENSE) · [规则来源](module/NOTICE)
