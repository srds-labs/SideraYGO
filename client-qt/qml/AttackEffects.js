.pragma library

function glow(c, radius, core, tint, edge) {
    const light=c.createRadialGradient(0,0,0,0,0,radius)
    light.addColorStop(0,core)
    light.addColorStop(0.32,tint)
    light.addColorStop(1,edge)
    c.fillStyle=light
    c.fillRect(-radius,-radius,2*radius,2*radius)
}

function flare(c,w,h,core,tint,edge) {
    c.save()
    c.scale(w,h)
    glow(c,1,core,tint,edge)
    c.restore()
}

function line(c,x,y,X,Y,w,color) {
    c.beginPath();c.moveTo(x,y);c.lineTo(X,Y)
    c.lineWidth=w;c.strokeStyle=color;c.stroke()
}

// 待机和宣言共用同一颗流星，亮核、外晕和细长的尾光随尺寸一起变化。
function meteor(c,x,y,angle,r,alpha) {
    c.save()
    c.translate(x,y)
    c.rotate(angle)
    c.scale(r,r)
    c.globalAlpha=alpha
    flare(c,33,15,"#fffced","#e8ffb844","#00ff9911")
    flare(c,12,5.7,"#ffffff","#fffff6c7","#00ffcf77")
    c.restore()
}

// 两侧亮核在前探进度的 44% 汇入流星，余下时间留给飞向目标的主光束。
const mergeTime=.44

// 沿卡片长边缓慢上行。收到宣言后从当前相位出发，拖尾按相同路径稍晚离开卡边。
function ready(c,halfWidth,phase,flow,join) {
    const t=Math.min(1,flow/mergeTime)
    for(const side of [-1,1]) {
        const x=side*(halfWidth+2)
        c.save()
        c.translate(x,0)
        c.globalAlpha=.68*(1-t*t)
        flare(c,11,61,"#ffdb79","#aaffb842","#00ff9612")
        flare(c,1.2,58,"#fff8d8","#ffffcb70","#00ffae32")
        c.restore()
        for(let i=0;i<2;i++) {
            const p=(phase+i*.5+(side>0 ? .08 : 0))%1
            const light=Math.sin(Math.PI*p)
            const alpha=light*(.65+.35*light)
            function edge(u) {
                return {x:x+side*(2+5*Math.sin(Math.PI*u)),y:53-110*u}
            }
            const start=edge(p)
            function at(lag) {
                const v=Math.min(1,Math.max(0,flow/mergeTime-lag*.64))
                if(!v)return edge(Math.max(0,p-Math.max(0,lag-t/.64)*.42))
                // 切线先沿长边，再朝光路收束。两侧在同一个投影点合流。
                const a=1-v
                return {x:start.x*a*a+2*(start.x+side*2)*v*a+join.x*v*v,
                        y:start.y*a*a+2*Math.min(start.y-15,-52)*v*a+join.y*v*v}
            }
            const head=at(0),behind=at(.04),tail=at(1)
            if(alpha<.02)continue
            c.beginPath()
            c.moveTo(head.x,head.y)
            for(let k=1;k<=14;k++) {
                const q=at(k/14)
                c.lineTo(q.x,q.y)
            }
            for(const w of [6,2.2,1]) {
                const g=c.createLinearGradient(tail.x,tail.y,head.x,head.y)
                g.addColorStop(0,"#00ffad26")
                g.addColorStop(.65,w===1?"#ffe89f":"#ffae28")
                g.addColorStop(1,w===1?"#ffffff":"#ffdf84")
                c.lineWidth=w
                c.strokeStyle=g
                c.globalAlpha=alpha*(w===6 ? .22 : w===1 ? 1 : .72)
                c.stroke()
            }
            meteor(c,head.x,head.y,Math.atan2(head.y-behind.y,head.x-behind.x),.47+.16*t,
                   alpha*Math.min(1,Math.max(0,(.51-flow)/.1)))
        }
    }
}

// 曲线采样点同时保留离桌位置和桌面垂足，沿用实体牌堆的相机。
function spatial(from,to,unit,rotation,direct,pull=0) {
    if(!from?.slot || !to?.slot || !from.table?.elevated || !unit)return null
    const project=from.table.elevated
    const a=from.slot,b=to.slot,dx=b.x-a.x,dy=b.y-a.y
    const len=Math.max(1,Math.hypot(dx,dy))
    const rad=rotation*Math.PI/180,cs=Math.cos(rad),sn=Math.sin(rad)
    function local(p){
        const x=(p.x-from.center.x)/unit,y=(p.y-from.center.y)/unit
        return {x:x*cs+y*sn,y:y*cs-x*sn}
    }
    // 水平投影严格沿两端连线。只有高度变化，顶点在路程中点。
    const start=Math.min(18,len*.1)-pull, run=len-start-(direct?12:0)
    const peak=Math.min(114,run*.23)
    const pts=[]
    const ref=project(a.x+1,a.y,0).x-project(a.x,a.y,0).x
    for(let i=0;i<=96;i++){
        const t=i/96,lift=4*t*(1-t),z=peak*lift
        const u=(start+run*t)/len
        const x=a.x+dx*u,y=a.y+dy*u
        const head=project(x,y,z),above=local(head),ground=local(project(x,y,0))
        const mag=(project(x+1,y,z).x-head.x)/ref
        pts.push({x:above.x,y:above.y,gx:ground.x,gy:ground.y,scale:mag,lift})
    }
    for(let i=0;i<=96;i++){
        const p=pts[i],prev=pts[Math.max(0,i-1)],next=pts[Math.min(96,i+1)]
        p.angle=Math.atan2(next.y-prev.y,next.x-prev.x)
    }
    // 屏幕弧长决定进度。分段重新采样不改抛物线的世界坐标。
    const lengths=[0],out=[pts[0]]
    for(let i=1;i<=96;i++)lengths.push(lengths[i-1]+Math.hypot(pts[i].x-pts[i-1].x,pts[i].y-pts[i-1].y))
    let k=1
    for(let n=1;n<96;n++){
        const u=n*lengths[96]/96
        while(k<96 && lengths[k]<u)k++
        const w=(u-lengths[k-1])/Math.max(.000001,lengths[k]-lengths[k-1])
        const a=pts[k-1],b=pts[k],p={}
        for(const key of ["x","y","gx","gy","scale","angle","lift"])p[key]=a[key]+(b[key]-a[key])*w
        out.push(p)
    }
    out.push(pts[96])
    return out
}

function declaration(c,span,direct,rotation,pass,arc,front) {
    if(!arc || front<=0)return
    const s=Math.min(1,(span-18)/128)
    function point(u) {
        const f=Math.min(1,Math.max(0,u))*96,i=Math.min(95,Math.floor(f)),k=f-i
        const a=arc[i],b=arc[i+1]
        return {x:a.x+(b.x-a.x)*k,y:a.y+(b.y-a.y)*k,
            gx:a.gx+(b.gx-a.gx)*k,gy:a.gy+(b.gy-a.gy)*k,
            scale:a.scale+(b.scale-a.scale)*k,lift:a.lift+(b.lift-a.lift)*k,
            angle:a.angle+(b.angle-a.angle)*k}
    }
    function thread(t,u,w,offset,color,alpha,base=false){
        if(u-t<.002||alpha<.003)return
        const n=Math.max(5,Math.ceil((u-t)*44))
        c.beginPath()
        for(let k=0;k<2;k++)for(let j=0;j<=n;j++){
            const q=k?1-j/n:j/n, a=t+(u-t)*q,p=point(a)
            const width=base?w*(.32+.68*q):w*(.12+.88*q)
            const h=s*p.scale*(offset*Math.sin(Math.PI*a)+(k?1:-1)*width)
            const x=p.x-h*Math.sin(p.angle),y=p.y+h*Math.cos(p.angle)
            if(!k&&!j)c.moveTo(x,y);else c.lineTo(x,y)
        }
        c.closePath()
        const p=point(t),r=point(u)
        const g=c.createLinearGradient(p.x,p.y,r.x,r.y)
        g.addColorStop(0,"#00000000");g.addColorStop(base ? 0.24:.86,color)
        g.addColorStop(1,color);c.globalAlpha=alpha;c.fillStyle=g;c.fill()
    }
    function spark(t,offset,size,alpha) {
        const p=point(t)
        const d=s*p.scale*offset*Math.sin(Math.PI*t)
        meteor(c,p.x-d*Math.sin(p.angle),p.y+d*Math.cos(p.angle),p.angle,
               size*s*p.scale*(1+.30*p.lift),alpha)
    }
    function litAt(u) {
        if(front>=1)return 1
        return Math.max(0,Math.min(1,(front-u)/Math.min(.16,1-front)))
    }
    const streaks=[]
    for(const [shift,life,size,lane] of [[0,.42,1.12,0],[.34,.35,.74,0],[.58,.51,.94,0]]){
        const q=((pass+1-shift)%1)/life
        if(q>=1)continue
        const u=.54*q+.46*q*q, a=Math.min(litAt(u),6*q,10*(1-q))
        if(!a)continue
        const p=point(u)
        streaks.push({u,a,size,lane,q})
        c.save()
        c.translate(p.gx,p.gy);c.rotate(-rotation*Math.PI/180)
        const r=(.42+p.lift*.8)*size*s
        c.globalAlpha=a*(.39-.19*p.lift)
        flare(c,64*r,33*r,"#b9ffd586","#89ffa835","#00ff9323")
        c.restore()
    }
    // 首次从卡面向外拉出光路，沿途的流星和落点都不提前亮起。
    const light=Math.min(1,front*5)
    thread(0,front,7,0,"#060a17",.63*light,true)
    for(let j=1;j<=5;j++)thread(0,front,2+3*j,0,"#ffac38",.083*light,true)
    thread(0,front,3.1,0,"#ffbc4d",.95*light,true)
    thread(0,front,1.25,0,"#fff4cb",light,true)
    thread(.12,front,1.05,1.7,"#ffe8a9",.68*light,true)
    if(front<1)spark(front,0,.95,Math.min(light,6*(1-front)))
    for(const {u,a,size,lane,q} of streaks) {
        const t=Math.max(0,u-(.17+.26*q)*size)
        for(const w of [11,6,3])thread(t,u,w*size,lane,w===3?"#fff9dc":"#ffce64",a*(w===3 ? 0.91:.33))
        spark(u,lane,size,a)
    }

    for(let i=0;i<31;i++){
        const r=Math.sin(i*44.71+4)**2,f=Math.sin(i*75.24+9)**2
        const q=(pass*(i%3+2)+r*.93+f*.33)%1
        const u=q*(.48+.52*q),a=Math.min(litAt(u),q*5,(1-q)*7)
        if(!a)continue
        const offset=(i%2?-1:1)*(4+f*13)
        thread(Math.max(0,u-(.026+r*.12)),u,.45+.72*f,offset,i%3?"#ffdb83":"#fffef6",a*.95)
        if(i%4===0)spark(u,offset,.21+.12*f,.72*a)
    }
    if(front<.84)return
    c.save()
    c.translate(arc[96].x,arc[96].y);c.rotate(arc[96].angle);c.scale(s,s)
    c.globalAlpha=(.88+.1*Math.sin(pass*6*Math.PI))*(front-.84)/.16
    flare(c,31,26,"#fff9de","#eaffb336","#00ffb32a")
    flare(c,9,8,"#ffffff","#ffffffff","#00fffac5")
    if(direct){
        c.rotate(-rotation*Math.PI/180-arc[96].angle)
        flare(c,83,3,"#ffffff","#e9ffd979","#00ffaf30")
    }
    c.restore()
}

function wake(c,travel,drive,progress) {
    const q=Math.max(0,(progress-.50)/.19)
    const length=travel*(.06+.94*drive)*(1-q*.85)
    c.globalAlpha=.95
    flare(c,114,82,"#fff3ca","#a4ffac33","#00ffc04a")
    for(let j=0;j<18;j++){
        const f=Math.sin(j*137.232+53)**2
        const r=Math.sin(j*34.33+2)**2
        const dx=-length*(.31+.66*r)
        const side=j%2?1:-1
        const y=(22+f*19)*side,v=y*(.08+r*.62)
        const g=c.createLinearGradient(dx,0,18,0)
        g.addColorStop(0,"#00ffc329");g.addColorStop(.65,"#aaffb031");g.addColorStop(.81,"#fffde0");g.addColorStop(1,"#00ffeb9f")
        const w=j<4?9:1+r*2
        c.globalAlpha=j<4 ? 0.45:.97
        c.beginPath();c.moveTo(dx,v);c.lineTo(-15,y-w);c.lineTo(18,y);c.lineTo(-15,y+w);c.closePath()
        c.fillStyle=g;c.fill()
    }
    for(let side of [-1,1]){
        c.save();c.translate(-23,side*42)
        c.globalAlpha=.94
        flare(c,104,12,"#fffedc","#ccffa832","#00ffa733")
        flare(c,123,1.7,"#ffffff","#ffffebb0","#00ffb72b")
        c.restore()
    }
}

// 以落点为原点。x 沿桌沿，y 朝桌内。冲压、冲开、散落共用一次命中。
function impact(c,t,rotation,direct){
    if(t<0 || t>=1)return
    const angle=rotation*Math.PI/180
    c.rotate((angle>0?Math.PI:0)-angle)
    const spread=direct?1.15:.78, fade=1-t, front=1-fade**5
    const flash=Math.exp(-15*t),press=Math.exp(-8*t)
    c.globalAlpha=fade**3
    flare(c,232,184,"#e6071120","#b0031124","#00061228")
    // 在桌面上贴地掠过的光，边缘向两侧冲开
    for(const side of [1,-1]){
        c.save();c.scale(side,1)
        c.translate((direct?201:125)*front*spread,0)
        c.globalAlpha=Math.min(1,(direct?1.36:1.1)*fade**(direct?3.3:5))
        flare(c,direct?96:53,12,"#fff4c2","#baffb633","#00ffad39")
        flare(c,direct?117:61,2.5,"#ffffff","#fffee3a2","#00ff8c1c")
        c.restore()
    }
    c.globalAlpha=fade**3
    flare(c,(60+135*front)*spread,28,"#ffffff","#c5ffb841","#00ff9b28")
    flare(c,(104+82*front)*spread,3,"#ffffff","#fffef3bb","#00ffad29")
    // 冲击弧只占余辉的前半段，随命中时钟一起变速，中心留给原有白核。
    const q=t*2
    if(q<1){
        c.save()
        c.globalAlpha=Math.sin(q*Math.PI)
        c.strokeStyle="#ffe296"
        c.lineWidth=.9+3*(1-q)
        c.scale(1,.73)
        const radius=36+62*(1-(1-q)**3)
        for(const mid of [-.63,.63,Math.PI-.63,Math.PI+.63]){
            c.beginPath()
            c.arc(0,0,radius,mid-.54,mid+.54)
            c.stroke()
        }
        c.restore()
        if(q<.53){
            c.globalAlpha=Math.sin(q*Math.PI/.53)
            flare(c,115,4,"#ffffff","#e7effcff","#00dcf5ff")
        }
    }
    const rnd=i=>{const x=Math.sin(i*99.432+53.78)*1458.894;return x-Math.floor(x)}
    // 光屑分束飞出，在同一气流内保持相近的方向，越小越早散开
    for(let i=0;i<140;i++){
        const j=i%23,k=Math.floor(i/23)
        const f=rnd(i+21),r=rnd(i+230),z=rnd(i+671)
        const age=(t-.087*z*z)/(1-.087*z*z)
        if(age<=0)continue
        const group=direct ? (j===18 ? .12 : .08+rnd(107+j)*1.29) : -1.5+rnd(j)*3.10
        const theta=group+(f-.5)*(.1+k*.04)
        const speed=(.62+.38*rnd(50+j))*(.40+.65*r)
        const dist=(direct?246:222)*speed, p=1-(1-age)**(3.9+f)
        const h=dist*Math.sin(theta), w=dist*Math.cos(theta)*(j===18?-1:rnd(j+735)>.5?1:-1)
        const x=w*p*(direct?spread:1), y=h*p+(direct?0:(angle>0?-1:1)*38*age*age)
        const vx=w*(direct?spread:1),vy=h+(direct?0:(angle>0?-1:1)*45*age)
        const tail=Math.min(dist*p,1+(.16+.84*z)*(k<3?116:47)*(1-age)**3.9)
        const length=Math.max(1,Math.hypot(vx,vy))
        const dx=tail*vx/length,dy=tail*vy/length
        const alpha=Math.min(1,(1-age)**(1.25+f)*1.7)*(.48+.52*r)
        c.globalAlpha=alpha
        if(tail>1.3){
            const g=c.createLinearGradient(x-dx,y-dy,x,y)
            g.addColorStop(0,"#00ff9f14");g.addColorStop(.7,"#c4ffb438");g.addColorStop(1,"#fffffae0")
            line(c,x-dx,y-dy,x,y,(k<2?3:1.5)*(.46+r)*fade,g)
        }
        if(k<2||i%5===0){
            c.save();c.translate(x,y);c.rotate(Math.atan2(vy,vx))
            flare(c,(4+22*fade**4)*r+2,2+4*r*fade,"#fffcdf","#baffbf56","#00ff9818")
            c.restore()
        }
        line(c,x-vx/length*(.65+3*r),y-vy/length*(.65+3*r),x,y,.6+1.25*f,z>.3?"#fff5d3":"#ffbd52")
    }
    // 贴近落点先过曝一瞬，白核收缩，细碎亮点保留更久
    c.globalAlpha=Math.min(1,press*1.13)
    flare(c,88+49*front,62+22*front,"#fff7d7","#daffac3b","#00ff9321")
    c.globalAlpha=Math.min(1,flash*1.6)
    flare(c,62,44,"#ffffffff","#ffffffff","#00ffea8b")
    c.globalAlpha=Math.min(1,fade**5*1.23)
    flare(c,48,31,"#ffffff","#fffff2bd","#00ffaf34")
    flare(c,107,3.6,"#ffffff","#fffffcf2","#00ff9143")
    c.globalAlpha=Math.min(1,2.6*flash)
    flare(c,42,28,"#ffffff","#ffffffff","#00ffffdd")
}
