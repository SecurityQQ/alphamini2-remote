# 优必选悟空2代机器人（AlphaMini 2 / AI Wukong）常见问题

**本项目可以在电脑上控制悟空2代：播放动作、行走、读取状态，不需要一直打开手机App。** 仅在一台固件为 v1.2.0.1 的国际版机器人上测试过。本项目与优必选无关，也不是刷机包。

## 悟空2代有SDK吗？

有安卓SDK。`opensdk-v1.0.6.aar` 和接口文档可以在第三方公开仓库 [Autodiscovery/alphamini2](https://github.com/Autodiscovery/alphamini2) 中找到。我没有找到官方公开下载页面，也没有测试过这个SDK。

## 第一代的 Python SDK 能用吗？

不能直接使用。本项目的 `tools/sdk_bridge.py` 只转发四个功能：播放动作、移动、动作列表和版本信息。

## 可以接入自己的大模型吗？

仅靠本项目不行，因为它不传输麦克风声音。需要在机器人上运行安卓应用，可参考 [chairunner-butler](https://github.com/cputoaster/chairunner-butler)（Gemini Live，我没有测试过）。

## 有刷机包吗？

没有。本项目不修改原厂固件。不建议安装其他地区的固件。

## 可以完全离线使用吗？

本项目的工具不行，命令需要经过优必选的服务器。

[English README](../README.md)
