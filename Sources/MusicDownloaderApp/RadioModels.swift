import Foundation
import MusicCore

struct ScenarioStation: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let colors: [UInt32]
    let keywords: [String]
    let sources: [MusicSource]
    let audiusGenre: String?

    static let all: [ScenarioStation] = [
        ScenarioStation(
            id: "night",
            title: "深夜独处",
            subtitle: "城市安静下来的时候",
            symbol: "moon.stars.fill",
            colors: [0x4C5FD5, 0x171A3A],
            keywords: ["深夜 情歌", "夜晚 安静", "孤独 华语"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "R&B/Soul"
        ),
        ScenarioStation(
            id: "commute",
            title: "通勤路上",
            subtitle: "给早晚高峰一点节奏",
            symbol: "tram.fill",
            colors: [0x1F7A6F, 0x0E2B2A],
            keywords: ["通勤 流行", "轻快 华语", "开车 节奏"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "focus",
            title: "专注心流",
            subtitle: "屏蔽噪音，进入状态",
            symbol: "brain.head.profile",
            colors: [0x3A6EA5, 0x111C2E],
            keywords: ["专注 纯音乐", "学习 钢琴", "Lo-Fi 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Lo-Fi"
        ),
        ScenarioStation(
            id: "workout",
            title: "运动燃脂",
            subtitle: "让心跳跟上鼓点",
            symbol: "figure.run",
            colors: [0xD9663D, 0x2E1512],
            keywords: ["运动 节奏", "跑步 燃脂", "高能 电子"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Hip-Hop/Rap"
        ),
        ScenarioStation(
            id: "rainy",
            title: "雨天窗前",
            subtitle: "适合发呆的慢歌",
            symbol: "cloud.rain.fill",
            colors: [0x5B7C99, 0x161F29],
            keywords: ["雨天 抒情", "雨 安静", "温柔 华语"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Lo-Fi"
        ),
        ScenarioStation(
            id: "cafe",
            title: "咖啡午后",
            subtitle: "慵懒一点也没关系",
            symbol: "cup.and.saucer.fill",
            colors: [0xB08047, 0x251C12],
            keywords: ["咖啡 爵士", "午后 Bossa Nova", "慵懒 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Jazz"
        ),
        ScenarioStation(
            id: "sleep",
            title: "睡前放松",
            subtitle: "把今天慢慢放下",
            symbol: "bed.double.fill",
            colors: [0x6C5EA8, 0x1B1830],
            keywords: ["助眠 轻音乐", "睡前 安静", "放松 钢琴"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Ambient"
        ),
        ScenarioStation(
            id: "nostalgia",
            title: "怀旧金曲",
            subtitle: "那些年循环过的歌",
            symbol: "clock.arrow.circlepath",
            colors: [0xA8554C, 0x2A1512],
            keywords: ["经典老歌 华语", "怀旧 金曲", "90年代 流行"],
            sources: [.kuwo, .netease, .kugou, .audius],
            audiusGenre: "Funk"
        ),
        ScenarioStation(
            id: "morning",
            title: "清晨唤醒",
            subtitle: "用一首歌打开今天",
            symbol: "sunrise.fill",
            colors: [0xD9984A, 0x2B1B0F],
            keywords: ["清晨 元气", "晨间 轻快", "阳光 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "drive",
            title: "自驾兜风",
            subtitle: "公路与风，一路向前",
            symbol: "car.fill",
            colors: [0x2F7FA8, 0x0E2230],
            keywords: ["开车 电子", "公路 摇滚", "兜风 节奏"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "party",
            title: "派对现场",
            subtitle: "把音量交给舞池",
            symbol: "party.popper.fill",
            colors: [0xC94F86, 0x2C0F22],
            keywords: ["派对 舞曲", "蹦迪 电子", "狂欢 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "yoga",
            title: "瑜伽冥想",
            subtitle: "跟着呼吸慢下来",
            symbol: "figure.mind.and.body",
            colors: [0x4F8A73, 0x10221C],
            keywords: ["冥想 放松", "瑜伽 轻音乐", "呼吸 纯音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Ambient"
        ),
        ScenarioStation(
            id: "emo",
            title: "深夜EMO",
            subtitle: "情绪在夜里被放大",
            symbol: "cloud.moon.fill",
            colors: [0x6A5ACD, 0x181530],
            keywords: ["emo 情歌", "伤感 华语", "深夜 慢歌"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "R&B/Soul"
        ),
        ScenarioStation(
            id: "heartbreak",
            title: "失恋疗伤",
            subtitle: "哭一场，然后继续走",
            symbol: "heart.slash.fill",
            colors: [0xB85C6B, 0x2A1218],
            keywords: ["失恋 情歌", "分手 伤感", "治愈 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "R&B/Soul"
        ),
        ScenarioStation(
            id: "crush",
            title: "心动时刻",
            subtitle: "连空气都是甜的",
            symbol: "heart.fill",
            colors: [0xE0699A, 0x2C1220],
            keywords: ["恋爱 甜歌", "心动 华语", "甜蜜 情歌"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "weekend",
            title: "周末宅家",
            subtitle: "不出门也很自在",
            symbol: "sofa.fill",
            colors: [0x7A8F6A, 0x1A2117],
            keywords: ["周末 轻松", "宅家 流行", "慵懒 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "sunset",
            title: "落日余晖",
            subtitle: "黄昏把城市染成金色",
            symbol: "sun.horizon.fill",
            colors: [0xE0844E, 0x2C1810],
            keywords: ["黄昏 抒情", "落日 氛围", "日落 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Chill"
        ),
        ScenarioStation(
            id: "seaside",
            title: "海边漫步",
            subtitle: "浪花把烦恼带走",
            symbol: "beach.umbrella.fill",
            colors: [0x3E9BC0, 0x0E2430],
            keywords: ["海边 轻快", "夏天 流行", "海浪 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Tropical House"
        ),
        ScenarioStation(
            id: "mountain",
            title: "山间清风",
            subtitle: "往高处走，心就开了",
            symbol: "mountain.2.fill",
            colors: [0x5E8C6A, 0x142019],
            keywords: ["山野 民谣", "自然 轻音乐", "户外 氛围"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
        ScenarioStation(
            id: "forest",
            title: "森林氧吧",
            subtitle: "在绿意里深呼吸",
            symbol: "tree.fill",
            colors: [0x3F7D5A, 0x0F1E16],
            keywords: ["森林 氛围", "自然 纯音乐", "鸟鸣 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Ambient"
        ),
        ScenarioStation(
            id: "snow",
            title: "雪天慢歌",
            subtitle: "世界忽然安静了",
            symbol: "cloud.snow.fill",
            colors: [0x8FB3CC, 0x1A2530],
            keywords: ["下雪 抒情", "冬天 华语", "冬日 安静"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Acoustic"
        ),
        ScenarioStation(
            id: "wind",
            title: "风里散步",
            subtitle: "沿着街道慢慢走",
            symbol: "wind",
            colors: [0x6D8CA8, 0x18222C],
            keywords: ["散步 轻快", "微风 民谣", "闲逛 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
        ScenarioStation(
            id: "city",
            title: "城市夜归",
            subtitle: "霓虹陪着你回家",
            symbol: "building.2.fill",
            colors: [0x5A6BD8, 0x141631],
            keywords: ["城市 夜景", "夜归 电子", "都市 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Downtempo"
        ),
        ScenarioStation(
            id: "subway",
            title: "地铁耳机",
            subtitle: "一格信号，一副耳机",
            symbol: "headphones",
            colors: [0x4E7FA8, 0x122130],
            keywords: ["地铁 通勤", "耳机 流行", "节奏 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "bus",
            title: "公交漫游",
            subtitle: "坐过站也没关系",
            symbol: "bus.fill",
            colors: [0x8A6A45, 0x221912],
            keywords: ["公交 民谣", "城市 漫游", "路上 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Indie"
        ),
        ScenarioStation(
            id: "cycling",
            title: "骑行追风",
            subtitle: "风在耳边呼啸",
            symbol: "figure.outdoor.cycle",
            colors: [0x3C8F7A, 0x0F241F],
            keywords: ["骑行 电子", "公路 节奏", "追风 摇滚"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "running",
            title: "晨跑夜跑",
            subtitle: "一步一步跑开情绪",
            symbol: "figure.run",
            colors: [0xD96B3F, 0x2C150F],
            keywords: ["跑步 节奏", "运动 电子", "高能 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Hip-Hop/Rap"
        ),
        ScenarioStation(
            id: "fitness",
            title: "健身房燃",
            subtitle: "再来一组，别停",
            symbol: "dumbbell.fill",
            colors: [0xC2543C, 0x291210],
            keywords: ["健身 鼓点", "力量 电子", "训练 燃"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "swimming",
            title: "泳池清凉",
            subtitle: "水下的世界很安静",
            symbol: "figure.pool.swim",
            colors: [0x3E9FBF, 0x0E2530],
            keywords: ["游泳 节奏", "清凉 电子", "夏日 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "House"
        ),
        ScenarioStation(
            id: "basketball",
            title: "球场节奏",
            subtitle: "球鞋摩擦地板的声音",
            symbol: "basketball.fill",
            colors: [0xC77A3E, 0x2A1A10],
            keywords: ["球场 嘻哈", "篮球 节奏", "运动 燃"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Hip-Hop/Rap"
        ),
        ScenarioStation(
            id: "gaming",
            title: "游戏开黑",
            subtitle: "今晚务必上分",
            symbol: "gamecontroller.fill",
            colors: [0x7A5BD6, 0x1A1432],
            keywords: ["游戏 电子", "开黑 燃", "电竞 节奏"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "study",
            title: "学习刷题",
            subtitle: "沉下心，一页一页来",
            symbol: "pencil.and.ruler.fill",
            colors: [0x4A7FA5, 0x111E2A],
            keywords: ["学习 专注", "自习 轻音乐", "刷题 Lo-Fi"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Lo-Fi"
        ),
        ScenarioStation(
            id: "reading",
            title: "读书时光",
            subtitle: "翻页声和背景乐",
            symbol: "book.fill",
            colors: [0x9A7B5A, 0x241C14],
            keywords: ["阅读 轻音乐", "读书 安静", "翻页 钢琴"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Acoustic"
        ),
        ScenarioStation(
            id: "work",
            title: "加班续命",
            subtitle: "再撑一下，快下班了",
            symbol: "briefcase.fill",
            colors: [0x5F7C8F, 0x161F26],
            keywords: ["加班 节奏", "工作 电子", "提神 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Lo-Fi"
        ),
        ScenarioStation(
            id: "cooking",
            title: "下厨做饭",
            subtitle: "锅里咕嘟，音响开着",
            symbol: "fork.knife",
            colors: [0xC48A4E, 0x2B1E12],
            keywords: ["做饭 轻快", "厨房 爵士", "居家 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Jazz"
        ),
        ScenarioStation(
            id: "baking",
            title: "烘焙甜点",
            subtitle: "烤箱里都是幸福味",
            symbol: "birthday.cake.fill",
            colors: [0xD9A15C, 0x2F2113],
            keywords: ["烘焙 爵士", "甜点 Bossa", "午后 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Bossa Nova"
        ),
        ScenarioStation(
            id: "shower",
            title: "洗澡哼歌",
            subtitle: "浴室就是主场",
            symbol: "shower.fill",
            colors: [0x4E9FC4, 0x102430],
            keywords: ["洗澡 嗨歌", "浴室 流行", "哼唱 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "karaoke",
            title: "KTV 麦霸",
            subtitle: "麦克风递过来就别客气",
            symbol: "music.mic",
            colors: [0xD05C86, 0x2D1220],
            keywords: ["KTV 金曲", "合唱 华语", "麦霸 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "concert",
            title: "现场蹦迪",
            subtitle: "灯光亮起，人群沸腾",
            symbol: "hifispeaker.fill",
            colors: [0xB44BD0, 0x26102E],
            keywords: ["现场 摇滚", "演唱会 燃", "Live 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Rock"
        ),
        ScenarioStation(
            id: "guitar",
            title: "木吉他时光",
            subtitle: "一把琴，一整个下午",
            symbol: "guitars",
            colors: [0xA86E46, 0x25180F],
            keywords: ["吉他 弹唱", "木吉他 民谣", "安静 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Acoustic"
        ),
        ScenarioStation(
            id: "piano",
            title: "深夜钢琴",
            subtitle: "琴键落下的每一步",
            symbol: "pianokeys",
            colors: [0x5C5F94, 0x15162A],
            keywords: ["钢琴 纯音乐", "深夜 钢琴", "安静 古典"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Classical"
        ),
        ScenarioStation(
            id: "classical",
            title: "古典乐章",
            subtitle: "把时间交给交响",
            symbol: "music.note.list",
            colors: [0x9C8352, 0x241E12],
            keywords: ["古典 交响", "室内乐 钢琴", "优雅 纯音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Classical"
        ),
        ScenarioStation(
            id: "jazz",
            title: "爵士微醺",
            subtitle: "萨克斯晃过午夜",
            symbol: "saxophone",
            colors: [0xB07A3F, 0x2A1B10],
            keywords: ["爵士 萨克斯", "微醺 爵士", "Blues 氛围"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Jazz"
        ),
        ScenarioStation(
            id: "electronic",
            title: "电音派对",
            subtitle: "低频推着心跳走",
            symbol: "bolt.fill",
            colors: [0x3FB8D9, 0x0D2430],
            keywords: ["电音 派对", "EDM 电子", "舞曲 燃"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "hiphop",
            title: "嘻哈街头",
            subtitle: "节拍就是态度",
            symbol: "mic.fill",
            colors: [0x8F6BD9, 0x1C1333],
            keywords: ["嘻哈 说唱", "街头 节奏", "Rap 燃"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Hip-Hop/Rap"
        ),
        ScenarioStation(
            id: "rock",
            title: "摇滚不死",
            subtitle: "吉他失真才痛快",
            symbol: "flame.fill",
            colors: [0xC94F4F, 0x2C1111],
            keywords: ["摇滚 经典", "乐队 现场", "吉他 燃"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Rock"
        ),
        ScenarioStation(
            id: "folk",
            title: "民谣旅途",
            subtitle: "每首歌都是一个故事",
            symbol: "suitcase.fill",
            colors: [0x7D9160, 0x1B2216],
            keywords: ["民谣 旅途", "吉他 弹唱", "故事 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
        ScenarioStation(
            id: "travel",
            title: "旅行出发",
            subtitle: "下一站，未知",
            symbol: "airplane",
            colors: [0x4AA3C9, 0x0F2330],
            keywords: ["旅行 轻快", "路上 流行", "出发 元气"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Indie"
        ),
        ScenarioStation(
            id: "happy",
            title: "快乐时光",
            subtitle: "把好心情放大",
            symbol: "face.smiling.fill",
            colors: [0xE0A03C, 0x2E1F10],
            keywords: ["快乐 元气", "好心情 流行", "开心 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "healing",
            title: "治愈时刻",
            subtitle: "慢慢把自己修好",
            symbol: "sparkles",
            colors: [0x5FA8A0, 0x122422],
            keywords: ["治愈 温柔", "疗愈 轻音乐", "暖心 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Acoustic"
        ),
        ScenarioStation(
            id: "lucky",
            title: "好运爆棚",
            subtitle: "今天适合许愿",
            symbol: "star.fill",
            colors: [0xE3B341, 0x2C2110],
            keywords: ["好运 元气", "幸运 流行", "锦鲤 神曲"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "pub",
            title: "小酒馆",
            subtitle: "一杯酒，一首歌",
            symbol: "wineglass.fill",
            colors: [0xB8703F, 0x28170E],
            keywords: ["小酒馆 民谣", "微醺 爵士", "酒吧 氛围"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Jazz"
        ),
        ScenarioStation(
            id: "dj",
            title: "DJ 打碟",
            subtitle: "让节拍接管今晚",
            symbol: "opticaldisc.fill",
            colors: [0x9B4FD9, 0x210F31],
            keywords: ["DJ 舞曲", "打碟 电子", "夜店 节奏"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "douyin",
            title: "抖音热歌",
            subtitle: "刷到就忍不住循环",
            symbol: "play.rectangle.fill",
            colors: [0xE05A7A, 0x2D1119],
            keywords: ["抖音 热歌", "短视频 神曲", "网络 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "cantonese",
            title: "粤语金曲",
            subtitle: "一开口就是故事",
            symbol: "character.bubble.fill",
            colors: [0x5C7EA8, 0x131F2C],
            keywords: ["粤语 经典", "港乐 金曲", "粤语 情歌"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "western",
            title: "欧美热歌",
            subtitle: "跟着榜单听世界",
            symbol: "globe.americas.fill",
            colors: [0x4B6FD0, 0x121A33],
            keywords: ["欧美 流行", "Billboard 热歌", "英文 节奏"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "guofeng",
            title: "国风古韵",
            subtitle: "一曲入画，一眼千年",
            symbol: "scroll.fill",
            colors: [0xA85A46, 0x281410],
            keywords: ["国风 古风", "戏腔 华语", "国潮 纯音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
        ScenarioStation(
            id: "anime",
            title: "二次元",
            subtitle: "热血与治愈都在这里",
            symbol: "eyes",
            colors: [0x5C8FD9, 0x141F33],
            keywords: ["二次元 动漫", "ACG 燃", "日系 治愈"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "kpop",
            title: "韩流热舞",
            subtitle: "跟着应援灯摇摆",
            symbol: "figure.dance",
            colors: [0xD45C9A, 0x2B1122],
            keywords: ["韩流 舞曲", "K-Pop 燃", "女团 男团"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "jpop",
            title: "日语流行",
            subtitle: "动漫之外的日系好歌",
            symbol: "music.mic",
            colors: [0xD9855C, 0x2C1810],
            keywords: ["日语 流行", "日系 治愈", "J-Pop 燃"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "square",
            title: "广场舞曲",
            subtitle: "音乐一响，全场开跳",
            symbol: "person.3.fill",
            colors: [0xD0663C, 0x2C150D],
            keywords: ["广场舞 神曲", "舞曲 节奏", "中老年 金曲"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "lazy",
            title: "躺平放空",
            subtitle: "什么都不想也很好",
            symbol: "hourglass",
            colors: [0x7D8A9A, 0x181E25],
            keywords: ["放空 轻音乐", "躺平 氛围", "慵懒 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Chill"
        ),
        ScenarioStation(
            id: "cleaning",
            title: "打扫房间",
            subtitle: "音乐一开，干劲就来",
            symbol: "wand.and.stars",
            colors: [0x5FA895, 0x12241F],
            keywords: ["打扫 轻快", "做家务 节奏", "清洁 元气"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "whitenoise",
            title: "白噪音",
            subtitle: "给大脑盖一条毯子",
            symbol: "waveform",
            colors: [0x6C7C8C, 0x141B22],
            keywords: ["白噪音 助眠", "白噪音 专注", "雨声 自然声"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Ambient"
        ),
        ScenarioStation(
            id: "nap",
            title: "午休小憩",
            subtitle: "二十分钟，满血复活",
            symbol: "moon.zzz.fill",
            colors: [0x7A72B8, 0x191631],
            keywords: ["午休 轻音乐", "小憩 放松", "安静 钢琴"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Ambient"
        ),
        ScenarioStation(
            id: "camping",
            title: "露营星空",
            subtitle: "帐篷外的虫鸣和吉他",
            symbol: "tent.fill",
            colors: [0x4F7A5C, 0x101E14],
            keywords: ["露营 民谣", "星空 氛围", "户外 吉他"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
        ScenarioStation(
            id: "hiking",
            title: "徒步山野",
            subtitle: "一步一步走进风景",
            symbol: "figure.hiking",
            colors: [0x5A8C5A, 0x132014],
            keywords: ["徒步 民谣", "登山 节奏", "山野 轻快"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
        ScenarioStation(
            id: "skiing",
            title: "滑雪季",
            subtitle: "雪道尽头是自由",
            symbol: "figure.skiing.downhill",
            colors: [0x7FA8C9, 0x16242E],
            keywords: ["滑雪 电子", "雪季 燃", "冬日 节奏"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Electronic"
        ),
        ScenarioStation(
            id: "boxing",
            title: "拳击燃脂",
            subtitle: "每一拳都算数",
            symbol: "figure.boxing",
            colors: [0xC9503F, 0x2B110E],
            keywords: ["拳击 鼓点", "搏击 燃", "训练 电子"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Hip-Hop/Rap"
        ),
        ScenarioStation(
            id: "coding",
            title: "编程心流",
            subtitle: "代码和节拍一起跑",
            symbol: "chevron.left.forwardslash.chevron.right",
            colors: [0x3F8C8C, 0x0F2222],
            keywords: ["编程 专注", "代码 Lo-Fi", "工作 电子"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Lo-Fi"
        ),
        ScenarioStation(
            id: "train",
            title: "火车旅途",
            subtitle: "窗外的风景在走",
            symbol: "train.side.front.car",
            colors: [0x6E8FA8, 0x17242C],
            keywords: ["火车 民谣", "旅途 华语", "列车 轻音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Indie"
        ),
        ScenarioStation(
            id: "wedding",
            title: "婚礼现场",
            subtitle: "今天只放幸福",
            symbol: "heart.circle.fill",
            colors: [0xD97A9A, 0x2D1520],
            keywords: ["婚礼 情歌", "幸福 华语", "浪漫 钢琴"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "christmas",
            title: "圣诞氛围",
            subtitle: "铃铛、热红酒和雪",
            symbol: "gift.fill",
            colors: [0xC9564F, 0x2A1210],
            keywords: ["圣诞 歌曲", "圣诞 爵士", "冬日 温暖"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Jazz"
        ),
        ScenarioStation(
            id: "graduation",
            title: "毕业季",
            subtitle: "告别之前，再唱一遍",
            symbol: "graduationcap.fill",
            colors: [0x5C74B8, 0x141A30],
            keywords: ["毕业 歌曲", "青春 华语", "校园 合唱"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Acoustic"
        ),
        ScenarioStation(
            id: "family",
            title: "亲子时光",
            subtitle: "大人小孩都能跟着唱",
            symbol: "figure.and.child.holdinghands",
            colors: [0xD9A05C, 0x2E2012],
            keywords: ["亲子 儿歌", "家庭 轻快", "儿童 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "indie",
            title: "独立音乐",
            subtitle: "不主流，但很对味",
            symbol: "music.quarternote.3",
            colors: [0x6C6C8C, 0x181825],
            keywords: ["独立音乐 华语", "小众 乐队", "Indie 摇滚"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Indie"
        ),
        ScenarioStation(
            id: "library",
            title: "图书馆",
            subtitle: "书页翻动，笔尖沙沙",
            symbol: "books.vertical.fill",
            colors: [0x8A7A5C, 0x221D14],
            keywords: ["图书馆 轻音乐", "自习 纯音乐", "安静 钢琴"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Lo-Fi"
        ),
        ScenarioStation(
            id: "instrumental",
            title: "轻音乐",
            subtitle: "不看歌词，只听旋律",
            symbol: "music.note",
            colors: [0x6C8FA8, 0x16222C],
            keywords: ["轻音乐 纯音乐", "放松 钢琴", "安静 器乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Acoustic"
        ),
        ScenarioStation(
            id: "romance",
            title: "浪漫情歌",
            subtitle: "把喜欢唱给你听",
            symbol: "heart.text.square.fill",
            colors: [0xD96A8A, 0x2C1320],
            keywords: ["浪漫 情歌", "告白 华语", "甜蜜 对唱"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "rnb",
            title: "R&B 慢摇",
            subtitle: "夜色里的松弛感",
            symbol: "moon.haze.fill",
            colors: [0x7A5C9A, 0x1C142B],
            keywords: ["R&B 慢歌", "节奏布鲁斯", "慵懒 华语"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "R&B/Soul"
        ),
        ScenarioStation(
            id: "zen",
            title: "佛系时间",
            subtitle: "不急，慢慢来",
            symbol: "leaf.fill",
            colors: [0x6C8C6A, 0x172117],
            keywords: ["佛系 轻音乐", "禅意 氛围", "平静 纯音乐"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Ambient"
        ),
        ScenarioStation(
            id: "sweetvoice",
            title: "甜美女声",
            subtitle: "耳朵会先心动",
            symbol: "waveform.badge.mic",
            colors: [0xE08AA8, 0x2C1520],
            keywords: ["甜美女声 华语", "女声 情歌", "治愈 女声"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Pop"
        ),
        ScenarioStation(
            id: "slack",
            title: "摸鱼时刻",
            subtitle: "工作先放一放",
            symbol: "fish.fill",
            colors: [0x4E9AA8, 0x10242A],
            keywords: ["摸鱼 轻快", "上班 放松", "办公室 流行"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Chill"
        ),
        ScenarioStation(
            id: "country",
            title: "乡村音乐",
            subtitle: "公路、木屋和晚风",
            symbol: "sun.max.fill",
            colors: [0xB08A4E, 0x2A1E10],
            keywords: ["乡村 音乐", "Country 民谣", "欧美 乡村"],
            sources: [.kuwo, .netease, .kugou, .qishui, .audius],
            audiusGenre: "Folk"
        ),
    ]

    static let featuredIDs: Set<String> = [
        "commute", "focus", "workout", "sleep", "emo", "heartbreak",
        "happy", "healing", "douyin", "guofeng",
    ]

    static func random() -> ScenarioStation {
        all.randomElement() ?? all[0]
    }
}