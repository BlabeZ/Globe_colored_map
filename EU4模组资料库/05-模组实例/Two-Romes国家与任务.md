# 从一个国家代号追到国色、任务与验收

关键词：Two Romes MAX MaximaCaesariensis brit_reclaim_the_north 1.37.5.0 国家改色 任务树

Two Romes 的 README 写明目标是 EU4 1.37.5.0。可以先沿着国家和任务两条线追到源文件，再看作者怎样验证结果。作者对完整联机测试另有保留。[M06]

1. **这个国家为什么呈现这种颜色？** 在项目参考笔记里搜 `MAX`，找到它映射到的 `countries/MaximaCaesariensis.txt`。在实际国家文件开头读 `color`，能找到红绿蓝三项为 `176 48 42`。旁边的 `revolutionary_colors` 是另一项设置。这条路径把抽象的国家代号对应到了真正要查的文件。[M07] [M08]
2. **这个任务如何告诉玩家去哪里，又怎样判断达标？** 在不列颠任务文件里搜 `brit_reclaim_the_north`。先找到前置任务 `brit_home_counties`，再逐段看高亮哪些省、条件检查哪些省，以及奖励怎么发。显示层和判定层分别看，最后再回到本地化键查玩家看到的说明。[M09] [M07]
3. **作者建议怎样验证？** 项目参考笔记先让读者关注本模组新增的错误日志，再进入开局检查。可把这个做法用于自己的国家改色：先确认能进地图，再用目标国家、地图模式和一张前后对照图记录结果。该项目的说明和源码已经阅读，当前项目的游戏表现仍需以后实测。[M07]

## 原文定位

- [M06] mitchelltrout，《Two Romes》。README 标 EU4 1.37.5.0；提交 17e8951e9809。定位：README 对照适用版本与测试状态。
- [M07] mitchelltrout，《Two Romes · REFERENCE.md》。项目文档；对应 README 的 1.37.5.0；提交 17e8951e9809。定位：开局检查；国家代号；任务的数据与文本。
- [M08] mitchelltrout，《Two Romes · MaximaCaesariensis.txt》。作者目标 EU4 1.37.5.0；提交 17e8951e9809。定位：开头国家颜色及革命配色。
- [M09] mitchelltrout，《Two Romes · two_romes_britannia_missions.txt》。作者目标 EU4 1.37.5.0；提交 17e8951e9809。定位：brit_reclaim_the_north 段；前置、地图高亮、拥有省份、奖励。

[M06]: https://github.com/mitchelltrout/eu4-rome-mod/blob/17e8951e98098188ce8593e6618dfc4352afc8e7/README.md
[M07]: https://raw.githubusercontent.com/mitchelltrout/eu4-rome-mod/17e8951e98098188ce8593e6618dfc4352afc8e7/mod/two_romes/REFERENCE.md
[M08]: https://raw.githubusercontent.com/mitchelltrout/eu4-rome-mod/17e8951e98098188ce8593e6618dfc4352afc8e7/mod/two_romes/common/countries/MaximaCaesariensis.txt
[M09]: https://github.com/mitchelltrout/eu4-rome-mod/blob/17e8951e98098188ce8593e6618dfc4352afc8e7/mod/two_romes/missions/two_romes_britannia_missions.txt
