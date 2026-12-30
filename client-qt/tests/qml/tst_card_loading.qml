import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: scene
    width: 140
    height: 201
    // 仅有 picture() 的旧图源仍可使用本地图，供原有切换和复用测试覆盖。
    QtObject {
        id: mockDisplay
        property string pictures: "ygopro"
        property var cache: ({})
        signal pictureReady(int code)
        function picture(code) { return cache[code] || "" }
    }
    Component {
        id: card
        App.CardTile {
            property var client: ({cardDisplay: mockDisplay,session:{request:{}}})
            anchors.fill: parent
        }
    }
    Component {
        id: thumbnail
        App.DeckThumbnail {
            property var client: ({cardDisplay: mockDisplay})
            anchors.fill: parent
        }
    }
    Component {
        id: projection
        App.DeckProjection {
            property var client: ({cardDisplay: mockDisplay})
        }
    }
    QtObject {
        id: indexedDisplay
        property string pictures: "ygopro"
        property var cache: ({})
        property var missing: ({})
        property int pictureRevision: 0
        signal pictureReady(int code)
        signal pictureFailed(int code)
        function requestPicture(code) { return cache[code] || "" }
        function picturePending(code) { return !cache[code] && !missing[code] }
        function resolve(code, source) {
            cache[code] = source
            if (source) pictureReady(code)
            else {
                missing[code] = true
                pictureFailed(code)
            }
        }
    }
    TestCase {
        name: "CardLoading"
        when: windowShown
        function init() {
            mockDisplay.pictures = "ygopro"
            mockDisplay.cache = ({})
            indexedDisplay.cache = ({})
            indexedDisplay.missing = ({})
        }

        function test_firstVisible_data() {
            return [{tag:"tile",component:card}, {tag:"thumbnail",component:thumbnail}]
        }
        function test_firstVisible(row) {
            const context={cardDisplay:indexedDisplay,session:{request:{}}}
            const data=client.cardInfo(89631139)
            const other=client.cardInfo(14558127)
            const background=grabImage(scene)
            const tile=createTemporaryObject(row.component,scene,{client:context,cardData:data,enabled:false})
            const art=findChild(tile,"cardArtwork")
            verify(art.loading)
            verify(grabImage(scene).equals(background),"查盘期间不出现标清、文字或空卡框")
            indexedDisplay.resolve(data.code,testDriver.avatarFixtureEndpoint()+"art/slow-first-"+row.tag)
            compare(art.status,Image.Loading)
            for (let i=0;i<180 && art.loading;++i) {
                verify(grabImage(scene).equals(background),"高清解码前不画临时图")
                wait(16)
            }
            compare(art.status,Image.Ready)
            verify(grabImage(scene).pixel(70,80).b>0.95)
            const hd=grabImage(scene)
            tile.cardData=Object.assign({},data,{instance:10})
            verify(grabImage(scene).equals(hd))
            tile.cardData=other
            verify(grabImage(scene).equals(background),"另一张卡不能留下上一张的正面")
            indexedDisplay.resolve(other.code,client.assets.cover.replace("cover.jpg","hd.webp"))
            tryCompare(art,"status",Image.Ready)
            fuzzyCompare(grabImage(scene).pixel(70,80).r,0x49/255,0.03)
        }
        function test_finalFallback() {
            const data=client.cardInfo(89631139)
            const tile=createTemporaryObject(card,scene,{cardData:data,enabled:false,
                client:{cardDisplay:indexedDisplay,session:{request:{}}}})
            const art=findChild(tile,"cardArtwork")
            verify(!tile.artworkReady)
            indexedDisplay.resolve(data.code,"")
            tryCompare(art,"status",Image.Ready)
            compare(art.faceUrl,data.image)
            const local=grabImage(tile)
            indexedDisplay.resolve(data.code,client.assets.cover.replace("cover.jpg","hd.webp"))
            compare(art.faceUrl,data.image)
            verify(grabImage(tile).equals(local))
            tile.cardData={known:false,kind:"hidden",code:data.code,image:data.image}
            indexedDisplay.pictureReady(data.code)
            compare(art.number,0)
            verify(!tile.artworkReady)
        }
        function test_installedRevision() {
            const data=client.cardInfo(89631139)
            const first=client.assets.cover.replace("cover.jpg","hd.webp")
            const updated=testDriver.avatarFixtureEndpoint()+"art/slow-pack-revision"
            indexedDisplay.cache[data.code]=first
            const tile=createTemporaryObject(card,scene,{cardData:data,enabled:false,
                client:{cardDisplay:indexedDisplay,session:{request:{}}}})
            const art=findChild(tile,"cardArtwork")
            tryCompare(art,"status",Image.Ready)
            const original=grabImage(tile)
            indexedDisplay.cache[data.code]=updated
            compare(art.faceUrl,first)
            ++indexedDisplay.pictureRevision
            compare(art.faceUrl,updated)
            compare(art.status,Image.Loading)
            verify(grabImage(tile).equals(original))
            tryCompare(art,"status",Image.Ready)
            verify(grabImage(tile).pixel(70,80).b>0.95)
            ++indexedDisplay.pictureRevision
            compare(art.status,Image.Ready)
        }
        function test_coldDisk() {
            const display=testDriver.offlineCardDisplay(1)
            const data=client.cardInfo(89631139)
            const background=grabImage(scene)
            const tile=createTemporaryObject(card,scene,{cardData:data,enabled:false,
                client:{cardDisplay:display,session:{request:{}}}})
            const art=findChild(tile,"cardArtwork")
            verify(display.picturePending(data.code))
            verify(grabImage(scene).equals(background))
            tryCompare(art,"status",Image.Ready)
            verify(art.faceUrl.endsWith("89631139.webp"))
            fuzzyCompare(grabImage(scene).pixel(70,80).r,0x49/255,0.03)
            const missing=client.cardInfo(14558127)
            tile.cardData=missing
            verify(!display.picturePending(missing.code))
            compare(art.faceUrl,missing.image)
            tryCompare(art,"status",Image.Ready)
            compare(art.faceUrl,missing.image)
            fuzzyCompare(grabImage(scene).pixel(70,80).r,0xad/255,0.03)
        }
        function test_directDecodeFailure() {
            const data=client.cardInfo(89631139)
            const url=testDriver.avatarFixtureEndpoint()+"missing-decode"
            indexedDisplay.resolve(data.code,url)
            ignoreWarning(/QML CardImage: Error transferring http:\/\/127\.0\.0\.1:\d+\/missing-decode - server replied: Not Found/)
            const tile=createTemporaryObject(thumbnail,scene,{cardData:data,client:{cardDisplay:indexedDisplay}})
            const art=findChild(tile,"cardArtwork")
            tryCompare(art,"status",Image.Error)
            tryVerify(()=>tile.artworkReady)
            compare(art.displayedSource.toString(),data.image)
            fuzzyCompare(grabImage(scene).pixel(70,80).r,0xad/255,0.03)
        }
        function test_preparedProjection() {
            const data=client.cardInfo(89631139)
            const context={cardDisplay:indexedDisplay}
            const home=createTemporaryObject(projection,scene,{client:context,sections:[{cards:[data]}]})
            wait(40)
            verify(home.loading && !home.displayedSections.length)
            indexedDisplay.resolve(data.code,client.assets.cover.replace("cover.jpg","hd.webp"))
            tryVerify(()=>!home.loading && home.mainCount===1)
            const hand=createTemporaryObject(card,scene,{client:context,cardData:data,enabled:false})
            const art=findChild(hand,"cardArtwork")
            compare(art.status,Image.Ready)
            fuzzyCompare(grabImage(hand).pixel(70,80).r,0x49/255,0.03)
        }
        function test_projectionHover() {
            const data = client.cardInfo(46986414)
            const home = createTemporaryObject(projection, scene, {
                maximumWidth: 130, maximumHeight: 160,
                sections: [{cards: Array(41).fill(data)}]
            })
            const tile = i => findChild(home, "projectedDeckCard-0-" + i)
            tryVerify(() => tile(40)?.artworkReady)
            const first = findChild(tile(0), "projectedArtwork")
            const last = findChild(tile(40), "projectedArtwork")
            verify(first.parent.clip)
            fuzzyCompare(first.parent.width, tile(1).x - tile(0).x, 0.01)
            compare(last.width, first.width)
            verify(!last.parent.clip, "末排最后一张保留完整卡图")
            const base = findChild(home, "projectionBase")
            function checkOpaque(hovered) {
                tryCompare(home, "inspecting", hovered)
                tryCompare(home, "hoverLift", hovered ? 3 : 0)
                compare(base.color.a, 1)
                compare(findChild(home, "projectedSection-0").parent.color.a, 1)
                compare(first.opacity, 1)
                compare(last.opacity, 1)
            }
            mouseMove(scene, 135, 190)
            checkOpaque(false)
            mouseMove(home, home.width / 2, home.height / 2)
            checkOpaque(true)
            mouseMove(scene, 135, 190)
            checkOpaque(false)
        }

        function test_reuseBackgroundSlots() {
            const base=testDriver.avatarFixtureEndpoint()+"art/"
            const list=(code,name)=>[{cards:[{code,name,image:base+name}]}]
            const home=createTemporaryObject(projection,scene,{sections:list(1,"A")})
            const tile=()=>findChild(home,"projectedDeckCard-0-0")
            tryVerify(()=>tile()?.artworkReady)
            const first=tile()
            home.sections=list(2,"B")
            tryVerify(()=>!home.loading && tile()?.cardData.code===2)
            home.sections=list(3,"slow-C")
            compare(tile().cardData.code,2)
            tryVerify(()=>!home.loading && tile()?.artworkReady)
            compare(tile(),first)
            compare(tile().cardData.code,3)
            compare(findChild(tile(),"projectedArtwork").source.toString(),base+"slow-C")
        }
        function test_projectionResizesOnlyAtTail() {
            const data = client.cardInfo(46986414)
            const list = n => [{cards: Array(n).fill(data)}]
            const home = createTemporaryObject(projection, scene, {sections: list(3)})
            const first = () => findChild(home, "projectedDeckCard-0-0")
            tryVerify(() => !home.loading && first()?.artworkReady)
            const slot = first()
            for (const count of [1, 2, 3, 4]) {
                home.sections = list(count)
                tryVerify(() => !home.loading && home.mainCount === count)
                verify(!!findChild(home, "projectedDeckCard-0-" + (count - 1)))
                compare(findChild(home, "projectedDeckCard-0-" + count), null)
                // 两个缓冲区轮流显示，第二次回到同一缓冲区时先缩短、再扩长。
                if (count === 2 || count === 4) compare(first(), slot)
            }
        }
        function test_retargetDuringRetraction() {
            const base=testDriver.avatarFixtureEndpoint()+"art/"
            const list=name=>[{cards:[{code:1,name,image:base+name}]}]
            const home=createTemporaryObject(projection,scene,{sections:list("A")})
            tryVerify(()=>!home.loading && home.displayedSections.length>0)
            home.animatePreview=true
            const swap=findChild(home,"deckPreviewSwap")
            let replaced=false, collapses=0
            home.previewAmountChanged.connect(()=>{if(home.previewAmount===0)++collapses})
            swap.runningChanged.connect(()=>{
                if(swap.running && !replaced){replaced=true;home.sections=list("slow-C")}
            })
            home.sections=list("B")
            tryVerify(()=>replaced && !home.loading)
            compare(home.displayedSections[0].cards[0].name,"slow-C")
            compare(collapses,1)
        }
        function test_projectionKeepsLocalThumbnailDuringUpgrade() {
            const data=client.cardInfo(14558127)
            const home=createTemporaryObject(projection,scene,{sections:[{cards:[data]}]})
            const tile=()=>findChild(home,"projectedDeckCard-0-0")
            tryVerify(()=>tile()?.artworkReady)
            mockDisplay.cache[data.code]=client.assets.cover.replace("cover.jpg","hd.webp")
            mockDisplay.pictureReady(data.code)
            verify(tile().artworkReady)
            tryCompare(findChild(tile(),"projectedArtwork"),"status",Image.Ready)
        }
        function test_deferredProjectionUsesLatestDeck() {
            const data = code => [{cards:[client.cardInfo(code)]}]
            const home = createTemporaryObject(projection,scene,{sections:data(46986414)})
            tryVerify(() => !home.loading && home.displayedSections.length === 1)
            home.deferUpdates=true
            home.sections=data(14558127)
            home.sections=data(89631139)
            waitForRendering(scene)
            compare(home.displayedSections[0].cards[0].code,46986414)
            home.deferUpdates=false
            tryVerify(() => !home.loading && home.displayedSections[0].cards[0].code===89631139)
        }

        function test_reuseProjection() {
            const data = client.cardInfo(46986414)
            mockDisplay.cache[data.code] = client.assets.cover.replace("cover.jpg", "hd.webp")
            const home = createTemporaryObject(projection, scene, {sections: [{cards: [data]}]})
            tryVerify(() => findChild(home, "projectedDeckCard-0-0")?.artworkReady)
            // 本地缩略图也会使 artworkReady 成立。确认首页已解码目标高清图，再检查后两处能否同步命中。
            const hd = findChild(home, "projectedArtwork")
            compare(hd.faceUrl, mockDisplay.cache[data.code])
            tryCompare(hd, "status", Image.Ready)
            for (const component of [card,thumbnail]) {
                const tile = createTemporaryObject(component, scene, {cardData: data})
                compare(findChild(tile, "cardArtwork").status, Image.Ready, "组卡和对局复用首页的高清图")
            }
        }

        function test_localUntilDecoded() {
            const first = client.cardInfo(14558127)
            const next = client.cardInfo(89631139)
            const tile = createTemporaryObject(card, scene, {cardData: first})
            verify(tile.artworkReady, "首次加载即有本地卡面")
            // 两种纯色分别代表标清和高清，用像素核对换图。
            mockDisplay.cache[first.code] = client.assets.cover.replace("cover.jpg", "hd.webp")
            mockDisplay.pictureReady(first.code)
            verify(tile.artworkReady, "切到高清时不露出文字占位")
            tryCompare(findChild(tile, "cardArtwork"), "status", Image.Ready)
            fuzzyCompare(grabImage(tile).pixel(70, 80).r, 0x49 / 255, 0.03)
            mockDisplay.cache[next.code] = Qt.resolvedUrl("../../qml/art/stardust.png").toString()
            tile.cardData = next
            verify(tile.artworkReady, "命中高清缓存时也先显示本地卡面")
            verify(grabImage(tile).pixel(70, 80).r > 0.55, "切卡不能沿用上一张图")
            if (captureDirectory) grabImage(tile).save(captureDirectory + "/card-local.png")
            tile.cardData = {kind: "hidden", known: false, code: next.code}
            wait(50)
            verify(!tile.artworkReady, "切到未知卡后不回填正面")
        }

        function test_stableUpgrade_data() {
            return [{tag:"对局与详情",component:card}, {tag:"组卡与换备",component:thumbnail}]
        }
        function test_stableUpgrade(row) {
            // 用有纹理的图片捕获尺寸变化。纯色图和 artworkReady 都分不出是否退回小图。
            const data = {code: 89631139, name: "A", image: Qt.resolvedUrl("../../qml/art/astral.jpg").toString()}
            const tile = createTemporaryObject(row.component, scene, {cardData:data})
            const image = findChild(tile, "cardArtwork")
            tryCompare(image, "status", Image.Ready)
            const before = grabImage(tile)
            mockDisplay.cache[data.code] = testDriver.avatarFixtureEndpoint() + "art/slow-upgrade-" + row.tag
            mockDisplay.pictureReady(data.code)
            compare(image.status, Image.Loading)
            verify(tile.artworkReady)
            verify(grabImage(tile).equals(before), "等待高清时必须逐像素保留当前卡面")
            tryCompare(image,"status",Image.Ready)
            verify(grabImage(tile).pixel(70,80).b > 0.95)
        }

        function test_sameCardAndReuse() {
            mouseMove(scene,-5,-5)
            const first = client.cardInfo(14558127)
            const next = client.cardInfo(89631139)
            const base = testDriver.avatarFixtureEndpoint() + "art/"
            mockDisplay.cache[first.code] = base + "first"
            const tile = createTemporaryObject(card, scene, {cardData:first, asyncPreview:true, enabled:false})
            const image = findChild(tile, "cardArtwork")
            tryCompare(image, "status", Image.Ready)
            const hd = grabImage(tile)
            verify(hd.pixel(70,80).r > 0.95)
            for (let i = 0; i < 5; ++i) {
                tile.cardData = Object.assign({},first,{instance:i})
                mockDisplay.pictureReady(first.code)
                compare(image.status,Image.Ready)
                verify(grabImage(tile).equals(hd))
            }
            mockDisplay.cache[first.code] = base + "slow-replace"
            mockDisplay.pictureReady(first.code)
            compare(image.status,Image.Loading)
            verify(grabImage(tile).equals(hd), "同卡新图未就绪时保持高清")
            tile.cardData = next
            tryCompare(image,"status",Image.Ready)
            fuzzyCompare(grabImage(tile).pixel(70,80).r,0xad/255,0.03)
            tile.cardData = first
            tile.cardData = {kind:"hidden",known:false,code:first.code,image:first.image}
            wait(550)
            compare(image.number,0)
            verify(!tile.artworkReady, "复用为暗牌后迟到的请求不能显示")
        }

        function test_diskCacheHandoff() {
            const display = testDriver.offlineCardDisplay(1)
            verify(!!display)
            compare(display.pictureTarget,"ygopro")
            const context = {cardDisplay:display}
            const data = client.cardInfo(89631139)
            const home = createTemporaryObject(projection,scene,{client:context,sections:[{cards:[data]}]})
            tryVerify(() => findChild(home,"projectedArtwork")?.faceUrl.endsWith("89631139.webp"))
            const hd = findChild(home,"projectedArtwork")
            tryCompare(hd,"status",Image.Ready)
            verify(hd.source.toString().startsWith("image://cardpicture/"))
            const editor = createTemporaryObject(thumbnail,scene,{client:context,cardData:data})
            compare(findChild(editor,"cardArtwork").status,Image.Ready)
            const hand = createTemporaryObject(card,scene,{client:context,cardData:data,asyncPreview:true})
            const art = findChild(hand,"cardArtwork")
            const other = client.cardInfo(14558127)
            for (let i = 0; i < 6; ++i) {
                compare(art.status, Image.Ready)
                fuzzyCompare(grabImage(hand).pixel(70,80).r,0x49/255,0.03)
                hand.cardData = other
                tryCompare(art,"status",Image.Ready)
                fuzzyCompare(grabImage(hand).pixel(70,80).r,0xad/255,0.03)
                hand.cardData = data
            }
        }

        function test_failedUpgrade() {
            const data = client.cardInfo(14558127)
            const tile = createTemporaryObject(thumbnail,scene,{cardData:data})
            const image = findChild(tile,"cardArtwork")
            const endpoint = testDriver.avatarFixtureEndpoint()
            tryCompare(image,"status",Image.Ready)
            // 无高清时保留本地图，有高清时保留上次成功解码的版本。
            for (const variant of ["local","hd"]) {
                if (variant==="hd") {
                    mockDisplay.cache[data.code]=endpoint+"art/hd"
                    mockDisplay.pictureReady(data.code)
                    tryCompare(image,"status",Image.Ready)
                    verify(grabImage(tile).pixel(70,80).r > 0.95)
                }
                const before=grabImage(tile)
                mockDisplay.cache[data.code]=endpoint+"missing-"+variant
                ignoreWarning(/QML CardImage: Error transferring http:\/\/127\.0\.0\.1:\d+\/missing-(local|hd) - server replied: Not Found/)
                mockDisplay.pictureReady(data.code)
                tryCompare(image,"status",Image.Error)
                verify(tile.artworkReady)
                verify(grabImage(tile).equals(before))
            }
        }

        function test_changePictureSet() {
            const data = client.cardInfo(14558127)
            const base = testDriver.avatarFixtureEndpoint()+"art/"
            mockDisplay.cache[data.code] = base+"slow-old-set"
            const tile = createTemporaryObject(card,scene,{cardData:data,asyncPreview:true,enabled:false})
            const image = findChild(tile,"cardArtwork")
            compare(image.status,Image.Loading)
            mockDisplay.pictures = "local"
            tryCompare(image,"status",Image.Ready)
            compare(image.source.toString(),data.image)
            mockDisplay.cache[data.code] = base+"new-set"
            mockDisplay.pictures = "jp"
            tryCompare(image,"status",Image.Ready)
            wait(550)
            compare(image.displayedSource.toString(),base+"new-set")
            verify(grabImage(tile).pixel(70,80).r > 0.95)
            tile.cardData = Object.assign({},data,{known:false})
            verify(!tile.artworkReady)
            compare(image.number,0)
        }
    }
}
