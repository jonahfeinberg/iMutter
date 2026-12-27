const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)]
const calm = matchMedia('(prefers-reduced-motion: reduce)')

// Menu on small screens
const menu = $('.menu'), nav = $('#nav')
const setMenu = open => { nav.classList.toggle('open', open); menu.setAttribute('aria-expanded', open) }
menu.onclick = () => setMenu(!nav.classList.contains('open'))
nav.onclick = e => { if (e.target.closest('a')) setMenu(false) }
addEventListener('keydown', e => { if (e.key === 'Escape' && nav.classList.contains('open')) { setMenu(false); menu.focus() } })
addEventListener('click', e => { if (!e.target.closest('.top')) setMenu(false) })

// The bubble glides over a messy sentence, swallows the junk, and what's left slides together. Same as the app's start screen.
const scenes = [
  // [said, typed]. Nothing typed means the bubble eats it. Nothing said means it pops out of the bubble.
  [['“um,', ''], ['let’s', 'Let’s'], ['meet', 'meet'], ['Tuesday,', ''], ['wait,', ''], ['I', ''], ['meant', ''], ['Thursday”', 'Thursday.']],
  [['“I', ''], ['can’t', ''], ['come.', ''], ['Scratch', ''], ['that.', ''], ['I’ll', 'I’ll'], ['be', 'be'], ['there', 'there'], ['at', 'at'], ['8”', '8.']],
  [['“that', 'That'], ['was', 'was'], ['so', 'so'], ['good,', 'good'], ['fire', ''], ['emoji”', ''], ['', '🔥']],
]
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), smooth = x => { x = clamp(x); return x * x * (3 - 2 * x) }
const settle = x => x <= 0 ? 0 : 1 - Math.exp(-6.5 * x) * Math.cos(5.2 * x)
const mix = (a, b, k) => a + (b - a) * k

function show(el) {
  const still = $('.still', el), bubble = document.createElement('div')
  let words = [], plan, at = 0, t = 0, last = 0, seen = true, paused = false, frame = 0, spot = null, back = null, pointer = null, popped = null
  const lean = { x: 0, y: 0 }
  bubble.className = 'bubble'
  still.className = 'sr'
  const stage = document.createElement('div')
  stage.setAttribute('aria-hidden', 'true')
  el.append(stage)

  function measure(texts, size) {
    const box = document.createElement('div'), pad = plan.isWide ? plan.d * 1.12 : 0
    box.className = 'measure'
    Object.assign(box.style, { fontSize: size + 'px', paddingInline: pad + 'px', paddingTop: plan.isWide ? 0 : plan.d * .62 + 'px' })
    const spans = texts.map(x => { const s = document.createElement('span'); s.textContent = x; if (x) box.append(s); return s })
    stage.append(box)
    const out = spans.map(s => s.isConnected ? { x: s.offsetLeft + s.offsetWidth / 2, y: s.offsetTop + s.offsetHeight / 2, w: s.offsetWidth } : null)
    box.remove()
    return out
  }

  function build() {
    const W = el.clientWidth, H = el.clientHeight, isWide = W > 720, scene = scenes[at]
    plan = { W, H, isWide, d: isWide ? 150 : 96 }
    const big = isWide ? 52 : Math.min(34, W / 10.5), small = big * (isWide ? .72 : .74)
    const from = measure(scene.map(w => w[0]), small), to = measure(scene.map(w => w[1]), big)
    const xs = from.filter(Boolean), d = plan.d
    plan.k = small / big
    plan.talk = .55
    plan.go = plan.talk + scene.length * .17 + .5
    plan.glide = 1.7
    plan.rest = [isWide ? d * .6 : W / 2 - W * .3, isWide ? H / 2 : d * .56]
    const ends = to.filter(Boolean), right = Math.max(...ends.map(p => p.x + p.w / 2))
    plan.end = isWide ? [Math.min(W - d * .56, right + d * .72), H / 2] : [W / 2 + W * .3, d * .56]
    plan.y = xs.reduce((s, p) => s + p.y, 0) / xs.length
    plan.left = Math.min(...xs.map(p => p.x)); plan.far = Math.max(...xs.map(p => p.x))
    plan.stop = plan.go + plan.glide + 3.6
    stage.replaceChildren()
    words = scene.map(([said, typed], i) => {
      const node = document.createElement('span')
      node.className = 'word'; node.style.fontSize = big + 'px'
      stage.append(node)
      // When the bubble reaches this word
      const p = from[i] || to[i], hit = plan.go + plan.glide * (.2 + .6 * clamp((p.x - plan.left) / Math.max(1, plan.far - plan.left)))
      return { node, said, typed, from: from[i], to: to[i], hit, born: plan.talk + i * .17 }
    })
    plan.join = Math.max(...words.filter(w => !w.typed || !w.said).map(w => w.hit)) - .1
    bubble.style.width = bubble.style.height = d + 'px'
    stage.append(bubble)
  }

  function where(t) {
    // Across the words while it's working, resting at the sides otherwise. Always one smooth curve.
    const k = smooth((t - plan.go) / plan.glide), [ax, ay] = plan.rest, [bx, by] = plan.end
    const dip = Math.sin(Math.PI * k)
    const x = mix(ax, bx, k), y = mix(ay, by, k) + dip * (plan.isWide ? -8 : plan.y - plan.rest[1])
    // Between sentences it glides home from wherever it was.
    const home = back ? smooth(t / .75) : 1
    return back ? [mix(back[0], x, home), mix(back[1], y, home)] : [x, y]
  }

  function draw() {
    const [bx, by] = where(t), [cx] = where(t + .03), d = plan.d, leave = smooth((t - plan.stop + .35) / .35)
    spot = [bx, by]
    const [px, py] = pointer || [bx, by], far = Math.hypot(px - bx, py - by) || 1, pull = pointer ? Math.min(20, far * .07) : 0
    lean.x += (pull * (px - bx) / far - lean.x) * .07; lean.y += (pull * (py - by) / far - lean.y) * .07
    // A click: a quick breath out, a snap to nothing, then it blows itself up again.
    let pop = 1
    if (popped !== null) {
      const p = (performance.now() - popped) / 1000
      pop = p < .08 ? 1 + .09 * Math.sin(p / .08 * Math.PI / 2) : p < .22 ? 1.09 * (1 - ((p - .08) / .14) ** 3) : p < .6 ? 0 : settle((p - .6) / .7)
      if (p > 2) popped = null
    }
    let gulp = 0
    for (const w of words) {
      const s = w.node, enter = smooth((t - w.born) / .28)
      let x, y, k, o, final = false
      if (!w.said) {
        const p = settle((t - w.hit) / .8)
        ;({ x, y } = w.to); x = mix(bx, x, clamp(p)); y = mix(by, y, clamp(p)); k = Math.max(0, p); o = t < w.hit ? 0 : 1 - leave; final = true
      } else if (!w.typed) {
        const p = clamp((t - w.hit + .18) / .4), pull = p * p
        x = mix(w.from.x, bx, pull); y = mix(w.from.y, by, pull) + 10 * (1 - enter); k = plan.k * (1 - pull * p); o = .68 * enter
        gulp += Math.exp(-(((t - w.hit - .2) / .1) ** 2))
      } else {
        const p = settle((t - Math.max(plan.join, w.hit)) / .85), sure = smooth((t - w.hit) / .3)
        x = mix(w.from.x, w.to.x, p); y = mix(w.from.y, w.to.y, p) + 10 * (1 - enter) - 14 * leave; k = mix(plan.k, 1, p); o = mix(.68, 1, sure) * enter * (1 - leave); final = p > .25
      }
      const text = final ? w.typed : w.said
      if (s.textContent !== text) { s.textContent = text; w.w = s.offsetWidth; w.h = s.offsetHeight }
      s.style.opacity = o
      s.style.transform = `translate(${x - w.w / 2}px, ${y - w.h / 2}px) scale(${k})`
    }
    // It swells from a bead, stretches the way it's going, and wobbles each time it eats a word.
    const c = performance.now() / 1000, grow = (back ? 1 : settle(t / .7)) * (1 + .035 * Math.min(1, gulp)), speed = clamp((cx - bx) / 14, -.12, .12)
    const talk = t > plan.talk && t < plan.go ? 1 : .35, wob = .028 * talk * Math.sin(c * 7) + .05 * Math.min(1, gulp) * Math.sin(c * 22)
    const turn = c * 26 % 360, lift = 5 * Math.sin(c * 1.3)
    bubble.style.transform = `translate(${bx - d / 2 + lean.x}px, ${by - d / 2 + lift + lean.y}px) scale(${grow * Math.max(0, pop)}) scale(${1 + speed + wob}, ${1 - speed - wob}) `
    bubble.style.borderRadius = `${50 + 3 * Math.sin(turn / 40)}% ${50 - 3 * Math.sin(turn / 40)}% ${50 + 3 * Math.cos(turn / 50)}% ${50 - 3 * Math.cos(turn / 50)}% / 50% 52% 48% 50%`
  }

  function next(i) { back = spot; at = i; build(); t = 0 }
  function tick(now) {
    frame = 0
    const dt = Math.min((now - last) / 1000, .05); last = now; t += dt
    if (t > plan.stop) next((at + 1) % scenes.length)
    draw(); run()
  }
  function run() { if (!frame && seen && !paused && !calm.matches && !document.hidden) frame = requestAnimationFrame(tick) }
  function start() { last = performance.now(); run() }
  // Without motion, show the finished sentence.
  function hold() { if (calm.matches) { t = plan.go + plan.glide + 2; draw() } }

  // The bubble leans toward the mouse, and pops when it's clicked. A click anywhere else pauses.
  const point = e => { const r = el.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top] }
  const near = e => { const [x, y] = point(e); return spot && Math.hypot(x - spot[0] - lean.x, y - spot[1] - lean.y) < plan.d * .56 }
  el.parentElement.addEventListener('pointermove', e => { if (e.pointerType === 'mouse') { pointer = point(e); el.style.cursor = near(e) ? 'pointer' : '' } })
  el.parentElement.addEventListener('pointerleave', () => { pointer = null })
  el.onclick = e => {
    if (near(e) && !calm.matches) { if (popped === null) popped = performance.now(); paused = false } else paused = !paused
    start()
  }
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; start() }).observe(el)
  document.addEventListener('visibilitychange', start)
  calm.addEventListener('change', () => { hold(); start() })
  let width = 0
  new ResizeObserver(() => { if (el.clientWidth !== width) { width = el.clientWidth; back = null; if (t < .8) t = .8; build(); draw() } }).observe(el)
  build(); width = el.clientWidth; hold(); draw(); start()
  // For checking single moments: imutterShow(1, 2.4)
  window.imutterShow = (i, s) => { paused = true; back = null; at = i; build(); t = s; draw() }
}
if ($('[data-show]')) show($('[data-show]'))

// Runs something the first time it's properly on screen. Without motion, the finished version just stays.
const once = (el, go, part = .45) => {
  if (!el || calm.matches) return
  const o = new IntersectionObserver(([e]) => { if (e.isIntersecting) { o.disconnect(); go() } }, { threshold: part })
  o.observe(el)
}
const wait = ms => new Promise(r => setTimeout(r, ms))

// The messy message, said out loud and cleaned up as it goes. The real words stay in the page for screen readers.
const messy = $('.messy')
if (messy && !calm.matches) {
  const said = $('.said p', messy), typed = $('.typed p', messy), fixes = $$('mark', typed).map(m => m.textContent)
  const word = (text, cls = '') => Object.assign(document.createElement('span'), { textContent: text, className: 'w ' + cls })
  // Split what was said into words, remembering which are junk and which get rewritten.
  const steps = []
  for (const part of [...said.childNodes]) {
    const kind = part.nodeName === 'S' ? 'junk' : part.nodeName === 'U' ? 'fix' : 'keep', box = part.nodeType === 3 ? document.createDocumentFragment() : part
    const words = part.textContent.split(/(\s+)/), group = []
    if (box === part) part.textContent = ''
    for (const w of words) {
      if (!w.trim()) { box.append(w); continue }
      const s = word(w); box.append(s); group.push(s)
    }
    if (box !== part) part.replaceWith(box)
    if (group.length) steps.push({ kind, words: group, box: part })
  }
  const live = document.createElement('p')
  live.className = 'live'; live.setAttribute('aria-hidden', 'true')
  messy.classList.add('ready')
  typed.style.minHeight = live.style.minHeight = Math.max(typed.offsetHeight, said.offsetHeight) + 'px'
  once($('.typed', messy), async () => {
    typed.className = 'sr'; typed.after(live)
    messy.classList.add('playing')
    const junk = []
    const clear = () => { for (const j of junk.splice(0)) { j.box.classList.add('cut'); j.spans.forEach(s => { s.style.width = s.offsetWidth + 'px'; s.offsetWidth; s.classList.add('gone'); setTimeout(() => { s.previousSibling?.remove(); s.remove() }, 400) }) } }
    for (const step of steps) {
      const spans = []
      for (const [i, w] of step.words.entries()) {
        w.classList.add('lit')
        // Punctuation after a rewritten part sticks to it.
        const glue = /^[?.!,]$/.test(w.textContent), s = word(w.textContent, 'new')
        live.append(glue || !live.firstChild ? '' : ' ', s); spans.push(s)
        await wait(glue ? 0 : 95 + 9 * w.textContent.length)
        if (step.kind !== 'junk' && i === 0) clear()
      }
      if (step.kind === 'junk') junk.push({ box: step.box, spans })
      if (step.kind === 'fix') {
        const m = Object.assign(document.createElement('mark'), { textContent: fixes.shift(), className: 'swap' })
        await wait(140)
        spans[0].before(m); spans.forEach((s, i) => { if (i) s.previousSibling.remove(); s.remove() })
        step.box.classList.add('done')
      }
    }
    clear()
    await wait(500)
    live.remove(); typed.className = ''
  }, .3)
}

// One sentence, typed as an email and a text at the same time.
const both = $('.both')
if (both && !calm.matches) {
  const lines = [$('.mail p:last-child', both), $('.text', both)].map(p => {
    const words = p.textContent.split(' ')
    p.textContent = ''
    return words.map((w, i) => { const s = document.createElement('span'); s.className = 'hush'; s.textContent = w; p.append(i ? ' ' : '', s); return s })
  })
  both.classList.add('ready')
  once(both, async () => {
    both.classList.add('playing')
    await wait(350)
    for (let i = 0; i < Math.max(...lines.map(l => l.length)); i++) { lines.forEach(l => l[i]?.classList.remove('hush')); await wait(105) }
  }, .55)
}

// Words bouncing around inside a Mac. They can't get out.
const mac = $('[data-mac]')
if (mac) {
  const screen = $('.screen', mac), all = $$('.bubble', mac).map((el, i) => ({ el, vx: [46, -38, 30][i], vy: [30, 42, -48][i], sx: 0, sy: 0 }))
  let W, H, last = 0, frame = 0, seen = false
  const size = () => {
    const w = screen.clientWidth, h = screen.clientHeight
    all.forEach(b => { b.r = b.el.offsetWidth / 2; b.x = b.x === undefined ? b.el.offsetLeft + b.r : b.x * w / W; b.y = b.y === undefined ? b.el.offsetTop + b.r : b.y * h / H; b.el.style.left = b.el.style.top = 0 })
    W = w; H = h; put()
  }
  const put = () => all.forEach(b => {
    b.x = clamp(b.x, b.r, W - b.r); b.y = clamp(b.y, b.r, H - b.r)
    b.el.style.transform = `translate(${b.x - b.r}px, ${b.y - b.r}px) scale(${1 - b.sx + b.sy * .7}, ${1 - b.sy + b.sx * .7})`
  })
  const tick = now => {
    frame = 0
    const dt = Math.min((now - last) / 1000, .04); last = now
    for (const b of all) {
      b.x += b.vx * dt; b.y += b.vy * dt; b.sx *= Math.exp(-7 * dt); b.sy *= Math.exp(-7 * dt)
      const hard = v => Math.min(.2, .07 + Math.abs(v) / 900)
      if (b.x < b.r && b.vx < 0 || b.x > W - b.r && b.vx > 0) { b.sx = hard(b.vx); b.vx *= -1 }
      if (b.y < b.r && b.vy < 0 || b.y > H - b.r && b.vy > 0) { b.sy = hard(b.vy); b.vy *= -1 }
      // A push from the mouse wears off.
      const speed = Math.hypot(b.vx, b.vy), k = speed > 62 ? Math.exp(-1.1 * dt) : 1
      b.vx *= k; b.vy *= k
    }
    all.forEach((a, i) => all.slice(i + 1).forEach(b => {
      const dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy) || 1, over = a.r + b.r - d
      if (over <= 0) return
      const nx = dx / d, ny = dy / d, p = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny
      a.x -= nx * over / 2; a.y -= ny * over / 2; b.x += nx * over / 2; b.y += ny * over / 2
      if (p > 0) { a.vx -= p * nx; a.vy -= p * ny; b.vx += p * nx; b.vy += p * ny }
    }))
    put(); go()
  }
  const go = () => { if (!frame && seen && !calm.matches && !document.hidden) frame = requestAnimationFrame(tick) }
  const wake = () => { last = performance.now(); go() }
  size()
  new ResizeObserver(() => { if (screen.clientWidth !== W) size() }).observe(screen)
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; wake() }).observe(mac)
  document.addEventListener('visibilitychange', wake); calm.addEventListener('change', wake)
  screen.onpointermove = e => {
    const r = screen.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top
    for (const b of all) { const dx = b.x - x, dy = b.y - y, d = Math.hypot(dx, dy) || 1; if (d < b.r + 4) { b.vx = dx / d * 260; b.vy = dy / d * 260 } }
  }
}

$$('.bars').forEach(b => { if (!calm.matches) { b.classList.add('ready'); once(b, () => b.classList.add('playing'), .8) } })

// The bubble on its own: click to pop it, and it blows itself back up.
const pool = $('[data-pop]')
if (pool) {
  const b = $('.bubble', pool)
  let busy = false
  const grow = () => b.animate([0, .06, .12, .2, .3, .4, .5, .62, .75, .88, 1].map(k => {
    const s = Math.max(0, settle(k * 1.3)), w = .16 * Math.exp(-4 * k) * Math.cos(k * 26)
    return { offset: k, transform: `scale(${s * (1 - w)}, ${s * (1 + w)})` }
  }), { duration: 900, fill: 'forwards' })
  pool.onclick = async () => {
    if (busy) return
    busy = true
    if (calm.matches) { b.style.visibility = 'hidden'; await new Promise(r => setTimeout(r, 500)); b.style.visibility = '' }
    else {
      await b.animate([{ transform: 'scale(1)' }, { transform: 'scale(1.09)', offset: .36, easing: 'cubic-bezier(.6, 0, 1, .6)' }, { transform: 'scale(0, 0)' }], { duration: 220, fill: 'forwards' }).finished
      await new Promise(r => setTimeout(r, 450))
      await grow().finished
    }
    busy = false
  }
}

// Marks the section being read.
const links = $$('.contents a')
if (links.length) {
  const heads = links.map(a => document.getElementById(a.hash.slice(1)))
  const mark = () => {
    const end = innerHeight + scrollY >= document.documentElement.scrollHeight - 4
    let on = end ? heads.length - 1 : heads.findLastIndex(h => h.getBoundingClientRect().top < innerHeight * .3)
    links.forEach((a, i) => i === Math.max(0, on) ? a.setAttribute('aria-current', 'true') : a.removeAttribute('aria-current'))
  }
  addEventListener('scroll', mark, { passive: true }); addEventListener('resize', mark); mark()
}

// A real run of iMutter, with its real times.
const replay = $('[data-replay]')
if (replay) {
  const log = [[.69, 'We'], [.86, 'We need'], [1.39, 'We need paper'], [1.57, 'We need paper and'], [1.91, 'We need paper and tape'], [2.4, 'We need paper and tape Change'], [2.71, 'We need paper and tape Change tape'], [2.86, 'We need paper and tape Change tape to'], [3.48, 'We need paper and tape Change tape to glue'], [3.78, 'We need paper and glue.']]
  const text = $('.text', replay), time = $('.time', replay), again = $('button', replay)
  let run = 0
  const play = () => {
    const id = ++run, start = performance.now()
    requestAnimationFrame(function step(now) {
      if (id !== run) return
      const t = Math.max(0, now - start) / 1000, i = log.findLastIndex(l => l[0] <= t)
      text.textContent = i < 0 ? '…' : log[i][1]
      time.textContent = Math.min(t, 3.8).toFixed(1) + ' s'
      if (t < 3.8) requestAnimationFrame(step)
    })
  }
  text.setAttribute('aria-hidden', 'true')
  again.hidden = false
  again.onclick = play
  if (!calm.matches) new IntersectionObserver(([e], o) => { if (e.isIntersecting) { o.disconnect(); play() } }, { threshold: .7 }).observe(replay)
}

const sounds = $('[data-sounds]')
if (sounds) {
  let playing = [], timer
  const stop = () => { clearTimeout(timer); playing.forEach(a => a.pause()); playing = []; $$('.on', sounds).forEach(b => b.classList.remove('on')) }
  sounds.onclick = async e => {
    const b = e.target.closest('button')
    if (!b) return
    stop()
    const pair = ['start', 'stop'].map(x => Object.assign(new Audio(`sounds/${b.dataset.s}-${x}.m4a`), { volume: .5 }))
    playing = pair
    b.classList.add('on')
    $('.status', sounds).textContent = ''
    pair[0].onended = () => { timer = setTimeout(() => pair[1].play(), 350) }
    pair[1].onended = () => { if (playing === pair) stop() }
    try { await pair[0].play() } catch (err) { if (playing === pair && err.name !== 'AbortError') { stop(); $('.status', sounds).textContent = 'That sound didn’t load. Try again in a moment.' } }
  }
}
