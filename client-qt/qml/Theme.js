.pragma library

// 全客户端共用的界面材质与状态色；卡图、玩家身份和操作状态各自保留语义。
var canvas = "#292d32"
var panel = "#393f46"
var panelRaised = "#3c444d"
var header = "#505a65"
var border = "#626c76"
var borderSoft = "#576572"
var text = "#eef2f5"
var secondary = "#d4e0ec"
var muted = "#b4c0cc"
var disabledText = "#8f9aa5"
var input = "#2b333c"
var chatOwn = "#354b49"
var chatOpponent = "#484248"
var chatObserver = "#3c4853"
var button = "#465563"
var buttonHover = "#566979"
var buttonDown = "#35434f"
var buttonDisabled = "#343e48"
var danger = "#994b55"
var dangerHover = "#b65d67"
var dangerDown = "#7c3842"
var dangerBorder = "#c77b83"
var own = "#a8e2cf"
var opponent = "#e8aaa2"
var gold = "#e7d3a5"
var primaryInk = "#18362e"
var primaryDown = "#83bfab"
var error = "#f0b2a7"
var number = "#f4eee0"
var increased = "#ade8d1"
var decreased = "#edb0a8"
var link = "#b8d9e9"
var badge = "#f02b3742"
var badgeBorder = "#8a8295a3"
var hud = "#293540"
var hudBorder = "#6a7d8c"
var stageTop = "#5a616a"
var stageMiddle = "#4b535d"
var stageBottom = "#3b444f"
var field = "#e033404b"
var fieldBorder = "#8a9ca8"
var fieldCell = "#35434f"
var fieldSide = "#394853"
var fieldLine = "#5b6c79"
var fieldOwnCorner = "#8bb9ac"
var fieldOpponentCorner = "#b69797"

// 动画的色彩强度独立于界面装饰色，浅色卡图上仍需能清楚辨认。
var available = "#fff096"
var active = "#a5f5ff"
var relation = "#ffb38a"
var defaultSetOpacityPercent = 26
var defaultSetBackPercent = 18
// 手牌没有场上的 faceDown 标记。知道对方手牌的身份不等于它正在公开。
function showsKnownBack(card, opponentHand) {
    if (card.empty || card.known === false || card.kind === "hidden") return false
    return opponentHand ? !card.publicHand : card.faceDown === true
}
var selected = "#adffe2"
var operable = "#dbd39a"
var outlineShadow = "#c01b2930"
