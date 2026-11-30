# Kawagotchiii

吉伊、小八、乌萨奇三只的养成小游戏：一起过日子、喂饭、洗澡、做饭请客、外出看流星、换装、过节、大胃王比赛、组队讨伐。
A fan-made virtual pet game for retro handhelds (muOS / PortMaster) and Android, built with LÖVE 11.

> **粉丝自制 · 非官方作品。** 角色与世界观版权归原作者ナガノ及相关权利方所有，本项目与官方无关，不作商业用途。权利方如有异议请提 issue，会立即处理。
> **Unofficial fan project.** Characters belong to Nagano and the respective rights holders. Non-commercial. Rights holders: please open an issue and it will be handled immediately.

## 怎么玩

- **电脑**：装 [LÖVE 11.x](https://love2d.org/)，然后 `love 小游戏LOVE`
- **掌机（muOS + PortMaster）**：看 [`小游戏LOVE/port/真机安装说明.md`](小游戏LOVE/port/真机安装说明.md)
- **安卓**：到 [Releases](https://github.com/LuDan592/Kawagotchiii/releases) 下载安装包（试玩版，开局自带 99,999 金币）

按键：方向键移动，`A` 确定，`B` 返回，`START` 暂停/设置（键盘 `Esc` / `P`）。支持中文、日本語、English。

## 目录

- `小游戏LOVE/`：游戏本体（Lua 源码、图片、音效）
- `小游戏LOVE/tests/`：自动测试（部分测试依赖没有公开的美术工具脚本）
- `小游戏LOVE/android/`、`小游戏LOVE/web/`：安卓包和网页版的打包脚本（安卓包带触屏虚拟按键）
- `掌机主题/`：muOS 的 Kawagotchiii 主题生成脚本

## 字体

界面字体是 [Fusion Pixel Font](https://github.com/TakWolf/fusion-pixel-font)（SIL OFL 1.1）。
