# KNOW-ALL 词库来源与维护

> V2.5 归档。V3.0 不再加载词库。下文记录的是旧版行为。

本次新增 282 条。原有 138 条沿用旧版，未逐条回溯来源。数学归入理科，论坛里的楼主按通用义处理。

词条的 source 对应下表。索引用于选词和核对话题，不能替代逐条释义审校。中文释义按聊天场景撰写，别名和语境线索为项目编辑补充。

萌娘百科部分经 moegirl.uk 与 moegirl.icu 镜像查阅，版本可能与主站不同。条目贡献者见各页历史，镜像所标明的[署名、非商业性使用、相同方式共享许可](https://creativecommons.org/licenses/by-nc-sa/4.0/deed.zh-hans)适用于其相应内容。此处链接供追溯，未导入百科正文。

|编号|查阅资料|新增数|
|---|---|---:|
|R0|[萌娘百科镜像 · ACG 圈用语](https://moegirl.uk/Template%3AACG%E5%9C%88%E7%94%A8%E8%AF%AD)|5|
|R1|[萌娘百科镜像 · 动画术语](https://moegirl.uk/index.php?title=Category%3A%E5%8A%A8%E7%94%BB%E6%9C%AF%E8%AF%AD&variant=zh-cn)|17|
|R2|[Canva · 50 design words to know](https://www.canva.com/learn/graphic-design-terms/)|38|
|R3|[Shopify · Marketing Terms](https://www.shopify.com/blog/marketing-terms)|37|
|R4|[MIT · A Dictionary for Linear Algebra](https://web.mit.edu/18.06/www/Essays/glossary.pdf)|49|
|R5|[Mailchimp · Marketing Glossary](https://mailchimp.com/marketing-glossary/)|8|
|R8|[萌娘百科镜像 · 弹幕文化](https://moegirl.uk/Template%3A%E5%BC%B9%E5%B9%95%E6%96%87%E5%8C%96)|6|
|R10|[萌娘百科镜像 · 游戏术语](https://moegirl.uk/Template%3A%E6%B8%B8%E6%88%8F%E6%9C%AF%E8%AF%AD)|29|
|R14|[萌娘百科镜像 · 萌宅用语](https://moegirl.uk/index.php?title=Template%3A%E8%90%8C%E5%AE%85%E7%94%A8%E8%AF%AD&variant=zh-hans)|35|
|R16|[萌娘百科镜像 · CP](https://moegirl.icu/zh-cn/CP)|6|
|R17|[人人都是产品经理 · 电商术语小词典](https://www.woshipm.com/it/4420106.html)|21|
|R18|[OpenStax · Calculus 1 §3](https://openstax.org/books/calculus-volume-1/pages/3-key-terms)|11|
|R19|[OpenStax · Calculus 1 §4](https://openstax.org/books/calculus-volume-1/pages/4-key-terms)|11|
|R20|[国家新闻出版署 · CY/T 29—2021 骑马订装书刊要求](https://www.nppa.gov.cn/xxgk/fdzdgknr/hybz/202210/P020221004609157531048.pdf)|6|
|R21|[Reddit Help · OP](https://support.reddithelp.com/hc/en-us/articles/205313845-What-do-these-expressions-mean)|1|
|R22|[Esports.net · Gaming terminology](https://www.esports.net/wiki/guides/esports-terminology/)|1|
|R23|[中国注册会计师协会 · CPA](https://www.cicpa.org.cn/xxfb/tzgg/202309/W020230926613880621395.pdf#page=45)|1|

## 如何维护

编辑 [Glossary.json](../macos/Glossary.json) 后重新启动。names 首项是主名，其余是独有别名。共享写法单独放入 shared，每个候选义的 clues 提供线索。direct 允许直接命中无歧义的主名。

例如 OP 在动画、游戏和论坛里有不同意思。自动模式下出现多组相互冲突的线索时，词库不选定唯一解释。手动指定二次元后，片头和游戏强度仍有两种可能。单独查词且缺乏明确语境时列出候选，整句不强加释义。
