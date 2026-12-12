# ZtbWrt CI — Airoha AN758x PON 云编译
> 固件免费开源分享。如果帮你省了事、省了心，欢迎扫码支持一下 ☕ —— 您的每一份心意，都是本ID继续编译、持续更新的动力
>
> <img src="docs/donate.png" alt="赞赏码" width="240"/>

---
基于 P3TERX `Actions-OpenWrt` 模板重构，源码指向 [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（默认分支 `master`），
## 支持的机型

| SoC | profile |
|-----|---------|
| AN7581 | `fiberhome_hg5382a` `fiberhome_hg5585f-ct` `fiberhome_hg5585f-cu` `gemtek_xg2010g` `nokia_xg-040g-md-ubi` `nokia_xg-040g-tf-ubi` `unionman_ung00a` `znxt_zn504xg-d` `znxt_zn515xg-d` |
| AN7583 | `nokia_xg-040g-mf` `nokia_xg-040g-mf-ubi` |

## Release 5 个变体(强烈推荐 openclash，honk，dae，honk&dae2者一起，啥都不带的)

- openclash：https://github.com/vernesong/OpenClash
- dae
- honk： https://github.com/QiuSimons/luci-app-daeuniverse
- 啥都不带版

另荐nikki-concord插件（nikki类似后端采用rust改写的mihomo内核concord）：  
https://github.com/Vialibrex/concord  
https://github.com/user-7392/nikki-concord

注意，本hub编译的404大佬的honk自带v2ray的geoip/site库（/user/share/v2ray/），在honk启动时候加入变量引入使用。


### AN7583 带硬解AES功能，AN7581带软解

## ☕ 赞赏支持

固件为**免费开源**分享。如果您觉得好用，欢迎扫码支持一杯咖啡，让ZTB有动力持续维护、继续编译更新。

<img src="docs/donate.png" alt="赞赏码" width="240"/>




## Upstream source tracking

- `luci-app-airoha-npu`: pinned to upstream `luanmuc/luci-app-airoha-npu` commit `a4a1f20a01718f9cda99ffbba0095866ff2c7772` (v1.3.1, release 2). The NPU dashboard's existing topology patch remains applied after checkout.
- `wuziwei/ponwrt-AN7581`: reference snapshot `f3c09fa03243b697a74cc2e2acf0b4dbd53ece65`. This legacy multi-profile build can target both AN7581 and AN7583 and different board families; the AN7581-only PPE/MT7530 patch overlay is therefore not injected unconditionally here. The XG-040G-MD-focused development branches carry the reviewed 934/935/999 patches.

RAMFree and its Simplified Chinese translation are selected for every profile by `diy-part2.sh` after the profile config is loaded; the Nokia MD profile also declares both package symbols explicitly.
