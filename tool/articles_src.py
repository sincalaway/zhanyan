#!/usr/bin/env python3
"""阅读模块示例数据 -> assets/data/articles.json

category: graded(分级阅读) / classic(经典名著节选) / daily(每日时文)
level:    beginner / intermediate / advanced
每段为英中对照，App 内可切换「仅英文 / 双语」。
"""
import json
import os

A = []


def art(id, title, title_cn, category, level, source, paras, emoji):
    A.append({
        'id': id, 'title': title, 'titleCn': title_cn, 'category': category,
        'level': level, 'source': source, 'emoji': emoji,
        'paragraphs': [{'en': e, 'cn': c} for e, c in paras],
    })


# ---------------- 分级阅读 · 初级 ----------------
art('g1', 'My Cat Mimi', '我的猫咪咪', 'graded', 'beginner', '斩言原创', [
    ('I have a little cat. Her name is Mimi. She is white and very soft.', '我有一只小猫，她叫咪咪。她是白色的，非常柔软。'),
    ('Mimi likes to sleep in the sun. She also likes to play with a red ball.', '咪咪喜欢在阳光下睡觉，也喜欢玩一个红色的球。'),
    ('Every morning, she sits by the window and watches the birds. I think she wants to be their friend.', '每天早上，她坐在窗边看鸟。我想她是想和它们交朋友。'),
], '🐱')
art('g2', 'A Rainy Day', '下雨天', 'graded', 'beginner', '斩言原创', [
    ('It is raining today. I cannot go to the park, so I stay at home.', '今天下雨了。我不能去公园，所以待在家里。'),
    ('I read a book about the sea and drink a cup of hot milk.', '我读了一本关于大海的书，喝了一杯热牛奶。'),
    ('In the afternoon, the rain stops and I see a rainbow. It is so beautiful!', '下午雨停了，我看到了一道彩虹，真美！'),
], '🌧️')
art('g3', 'The Best Breakfast', '最棒的早餐', 'graded', 'beginner', '斩言原创', [
    ('My mother gets up early every day. She makes breakfast for the family.', '妈妈每天都起得很早，为全家做早餐。'),
    ('We have eggs, bread and fruit. My little brother always wants a banana.', '我们吃鸡蛋、面包和水果。我弟弟总是想要一根香蕉。'),
    ('Breakfast gives us energy. It is the most important meal of the day.', '早餐给我们能量，它是一天中最重要的一餐。'),
], '🍳')

# ---------------- 分级阅读 · 中级 ----------------
art('g4', 'Why We Forget', '我们为什么会遗忘', 'graded', 'intermediate', '斩言原创', [
    ('In the 1880s, a German scientist named Hermann Ebbinghaus studied how quickly people forget new information.', '19 世纪 80 年代，德国科学家艾宾浩斯研究了人们遗忘新信息的速度。'),
    ('He found that we lose most of what we learn within the first day. This pattern is now called the forgetting curve.', '他发现，我们学到的大部分内容在第一天内就会遗忘。这种规律如今被称为遗忘曲线。'),
    ('The good news is that each review makes the memory stronger and the curve flatter. That is why spaced review works so well.', '好消息是，每一次复习都会让记忆更牢固，曲线更平缓。这就是间隔复习如此有效的原因。'),
], '🧠')
art('g5', 'The Secret Life of Bees', '蜜蜂的秘密生活', 'graded', 'intermediate', '斩言原创', [
    ('A single bee colony can contain up to sixty thousand bees, and every one of them has a job.', '一个蜂群可以有多达六万只蜜蜂，每一只都有自己的工作。'),
    ('Worker bees collect nectar, build wax cells and protect the hive, while the queen lays eggs.', '工蜂采集花蜜、建造蜂巢、保卫蜂房，而蜂王负责产卵。'),
    ('Bees also pollinate many of the crops we eat. Without them, our supermarkets would look very different.', '蜜蜂还为我们吃的许多农作物授粉。没有它们，超市会变得大不一样。'),
], '🐝')
art('g6', 'Learning a Language Online', '在线学语言', 'graded', 'intermediate', '斩言原创', [
    ('More and more people are learning languages with apps on their phones.', '越来越多的人用手机应用学习语言。'),
    ('Short daily practice is more effective than one long lesson a week, because the brain needs regular review.', '每天短时练习比每周上一次长课更有效，因为大脑需要规律的复习。'),
    ('However, apps work best when learners also speak with real people and read things they enjoy.', '不过，学习者若同时与真人交流、阅读自己喜欢的内容，应用的效果才最好。'),
], '📱')

# ---------------- 分级阅读 · 高级 ----------------
art('g7', 'The Paradox of Choice', '选择的悖论', 'graded', 'advanced', '斩言原创', [
    ('Conventional wisdom holds that more options lead to greater satisfaction, yet psychologists have found a surprising paradox.', '传统观念认为，选择越多满意度越高，但心理学家发现了一个令人意外的悖论。'),
    ('When confronted with an overwhelming number of alternatives, people often experience anxiety, delay their decisions, or regret the choices they eventually make.', '面对数量多到难以招架的选项时，人们常常感到焦虑、拖延决定，或对最终的选择感到后悔。'),
    ('Some researchers therefore argue that deliberately limiting our options can be a legitimate strategy for improving well-being.', '因此一些研究者认为，有意限制自己的选择，可以成为提升幸福感的正当策略。'),
], '🔀')
art('g8', 'Cities and Climate', '城市与气候', 'graded', 'advanced', '斩言原创', [
    ('Urbanization is one of the defining trends of our century: more than half of humanity now lives in cities.', '城市化是本世纪最具标志性的趋势之一：如今超过一半的人类居住在城市。'),
    ('Dense cities can be remarkably efficient, since public transport and shared infrastructure reduce energy consumption per person.', '高密度城市可能非常高效，因为公共交通和共享基础设施降低了人均能耗。'),
    ('Yet poorly planned growth undermines these benefits, producing traffic congestion, pollution and the so-called urban heat island effect.', '然而缺乏规划的扩张会削弱这些优势，带来交通拥堵、污染以及所谓的城市热岛效应。'),
], '🌆')
art('g9', 'The Science of Sleep', '睡眠的科学', 'graded', 'advanced', '斩言原创', [
    ('Far from being a passive state, sleep is a period of intense neurological activity that is indispensable for cognitive function.', '睡眠远非一种被动状态，而是神经活动十分活跃的时期，对认知功能不可或缺。'),
    ('During deep sleep, the brain consolidates memories, transferring them from short-term to long-term storage.', '在深度睡眠中，大脑会巩固记忆，把它们从短期存储转入长期存储。'),
    ('Chronic sleep deprivation, by contrast, impairs attention and judgement and has been linked to a range of health problems.', '相反，长期睡眠不足会损害注意力和判断力，并与一系列健康问题相关。'),
], '😴')

# ---------------- 经典名著节选（公版） ----------------
art('c1', 'Pride and Prejudice (Chapter 1)', '傲慢与偏见（第一章）', 'classic', 'advanced', 'Jane Austen, 1813', [
    ('It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife.', '凡是有钱的单身汉，总想娶位太太，这已经成了一条举世公认的真理。'),
    ('However little known the feelings or views of such a man may be on his first entering a neighbourhood, this truth is so well fixed in the minds of the surrounding families, that he is considered the rightful property of some one or other of their daughters.', '这样的单身汉，每逢新搬到一个地方，四邻八舍虽然完全不了解他的性情如何、见解如何，可是，既然这样的一条真理早已在人们心目中根深蒂固，因此人们总是把他看作自己某一个女儿理所应得的一笔财产。'),
], '💍')
art('c2', "Alice's Adventures in Wonderland (Chapter 1)", '爱丽丝梦游仙境（第一章）', 'classic', 'intermediate', 'Lewis Carroll, 1865', [
    ('Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do.', '爱丽丝和姐姐坐在河岸上，无所事事，开始觉得非常厌倦。'),
    ("Once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it, 'and what is the use of a book,' thought Alice, 'without pictures or conversations?'", '她朝姐姐正在读的书瞄了一两眼，可书里既没有插图也没有对话。“一本书没有插图也没有对话，”爱丽丝想，“那有什么用呢？”'),
    ('Suddenly a White Rabbit with pink eyes ran close by her.', '突然，一只粉红眼睛的白兔从她身边跑过。'),
], '🐇')
art('c3', 'A Scandal in Bohemia', '波西米亚丑闻', 'classic', 'advanced', 'Arthur Conan Doyle, 1891', [
    ('To Sherlock Holmes she is always the woman. I have seldom heard him mention her under any other name.', '对夏洛克·福尔摩斯来说，她永远是“那位女士”。我很少听他用别的称呼提起她。'),
    ('In his eyes she eclipses and predominates the whole of her sex.', '在他眼中，她的光彩盖过了所有女性。'),
    ("'You see, but you do not observe,' said Holmes. 'The distinction is clear.'", '“你是在看，但你没有观察，”福尔摩斯说，“这两者区别很明显。”'),
], '🕵️')

# ---------------- 每日时文（静态示例） ----------------
art('d1', 'Robots Learn to Fold Laundry', '机器人学会叠衣服', 'daily', 'intermediate', '斩言每日时文 · 科技', [
    ('Engineers have built a robot that can fold a basket of laundry in about ten minutes.', '工程师们造出了一台机器人，大约十分钟就能叠好一篮衣服。'),
    ('The robot uses cameras and artificial intelligence to recognize shirts, towels and socks.', '这台机器人借助摄像头和人工智能识别衬衫、毛巾和袜子。'),
    ('Its makers hope it will one day help elderly people with daily chores.', '研发者希望它有朝一日能帮助老年人完成日常家务。'),
], '🤖')
art('d2', 'Green Roofs Cool Down Cities', '屋顶绿化为城市降温', 'daily', 'advanced', '斩言每日时文 · 环境', [
    ('A growing number of cities are covering rooftops with plants to fight rising summer temperatures.', '越来越多的城市在屋顶种上植物，以应对日益升高的夏季气温。'),
    ('Green roofs absorb rainwater, provide habitat for insects and can lower indoor temperatures by several degrees.', '屋顶绿化能吸收雨水、为昆虫提供栖息地，还能让室内温度降低几度。'),
    ('Experts say the approach is a sustainable and relatively cheap way to make urban life more comfortable.', '专家表示，这是一种可持续且相对低成本的方法，能让城市生活更舒适。'),
], '🌿')
art('d3', 'Students Swap Phones for Books', '学生用书本换下手机', 'daily', 'beginner', '斩言每日时文 · 校园', [
    ('A school in Spain asked students to leave their phones at home for one month.', '西班牙一所学校让学生们把手机留在家里一个月。'),
    ('Instead, the library opened every lunch break, and many students started reading novels.', '取而代之的是，图书馆每个午休都开放，许多学生开始读小说。'),
    ('"I read four books this month," said one student. "I did not know reading could be so fun."', '“这个月我读了四本书，”一名学生说，“我以前不知道读书这么有趣。”'),
], '📚')

def merge_parts(root):
    """tool/articles_parts/<category>.json 存在时整体替换该分类（长篇版本）。"""
    global A
    parts = os.path.join(root, 'tool', 'articles_parts')
    for cat in ('graded', 'classic', 'daily'):
        f = os.path.join(parts, cat + '.json')
        if not os.path.exists(f):
            continue
        items = json.load(open(f, encoding='utf-8'))
        assert all(i['category'] == cat and i['paragraphs'] for i in items), f
        A = [a for a in A if a['category'] != cat] + items
    order = {'graded': 0, 'classic': 1, 'daily': 2}
    A.sort(key=lambda a: (order[a['category']], int(a['id'][1:])))


if __name__ == '__main__':
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    merge_parts(root)
    out = os.path.join(root, 'assets', 'data', 'articles.json')
    with open(out, 'w', encoding='utf-8') as f:
        json.dump(A, f, ensure_ascii=False, indent=1)
    print(len(A), 'articles')
