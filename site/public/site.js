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

// Words floating around inside a Mac as soft bubbles. Grab one, throw it, or click to pop it. They can't get out.
const mac = $('[data-mac]')
if (mac) {
  const screen = $('.screen', mac), more = ['Hey Maya!', 'tbh', '7:30', 'uh,', 'glue', '😴', 'Friday', 'wait,'], K = 170, SPRING = 20, DAMP = 4.6
  const all = $$('.ball', mac).map((el, i) => ({
    el, glass: $('i', el), label: $('b', el), x: null, y: null, vx: [30, -26, 14, -20, 24][i], vy: [16, 24, -28, -14, -18][i],
    // How it's stretched: a is wide or tall, b is along the diagonals. Both spring back, which makes the wobble.
    a: 0, b: 0, va: 0, vb: 0, size: 1, popped: null, phase: i * 1.7,
  }))
  const icon = b => b.label.classList.toggle('icon', /\p{Extended_Pictographic}/u.test(b.label.textContent) && !/\d/.test(b.label.textContent))
  all.forEach(icon)
  let W, H, last = 0, frame = 0, seen = false, held = null, clock = 0
  const size = () => {
    const w = screen.clientWidth, h = screen.clientHeight
    for (const b of all) {
      b.full = b.el.offsetWidth / 2
      b.x = b.x === null ? b.el.offsetLeft + b.full : b.x * w / W; b.y = b.y === null ? b.el.offsetTop + b.full : b.y * h / H
      b.el.style.left = b.el.style.top = 0
    }
    W = w; H = h; put()
  }
  const hit = (b, nx, ny, force, h) => {
    b.vx += nx * force * h; b.vy += ny * force * h
    b.va -= force * h * .017 * (nx * nx - ny * ny); b.vb -= force * h * .017 * 2 * nx * ny
  }
  const step = h => {
    for (const b of all) {
      const r = b.r = Math.max(1, b.full * b.size)
      if (held?.b === b) { b.vx += ((held.x - b.x) * 190 - b.vx * 22) * h; b.vy += ((held.y - b.y) * 190 - b.vy * 22) * h }
      else {
        // It wanders slowly by itself. Anything faster than that came from a throw, and wears off.
        b.vx += 16 * Math.sin(clock * .5 + b.phase) * h; b.vy += 16 * Math.cos(clock * .43 + b.phase * 2) * h
        const speed = Math.hypot(b.vx, b.vy) || 1, want = clamp(speed, 20, 40)
        const k = 1 + (want / speed - 1) * 1.3 * h
        b.vx *= k; b.vy *= k
      }
      if (b.x < r) hit(b, 1, 0, K * (r - b.x), h)
      if (b.x > W - r) hit(b, -1, 0, K * (b.x - W + r), h)
      if (b.y < r) hit(b, 0, 1, K * (r - b.y), h)
      if (b.y > H - r) hit(b, 0, -1, K * (b.y - H + r), h)
    }
    for (let i = 0; i < all.length; i++) for (let j = i + 1; j < all.length; j++) {
      const a = all[i], b = all[j], dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy) || 1, over = a.r + b.r - d
      if (over <= 0) continue
      const heavy = a.r * a.r + b.r * b.r, f = 260 * over
      hit(a, -dx / d, -dy / d, f * 2 * b.r * b.r / heavy, h); hit(b, dx / d, dy / d, f * 2 * a.r * a.r / heavy, h)
    }
    for (const b of all) {
      b.x += b.vx * h; b.y += b.vy * h
      const deep = b.r * .66
      if (b.x < deep || b.x > W - deep) { b.x = clamp(b.x, deep, W - deep); b.vx *= .5 }
      if (b.y < deep || b.y > H - deep) { b.y = clamp(b.y, deep, H - deep); b.vy *= .5 }
      b.va += (-SPRING * SPRING * b.a - DAMP * b.va) * h; b.vb += (-SPRING * SPRING * b.b - DAMP * b.vb) * h
      b.a = clamp(b.a + b.va * h, -.2, .2); b.b = clamp(b.b + b.vb * h, -.2, .2)
    }
  }
  const put = () => {
    for (const b of all) {
      const r = b.r = Math.max(.01, b.full * b.size), left = Math.min(r, b.x), right = Math.min(r, W - b.x), up = Math.min(r, b.y), down = Math.min(r, H - b.y)
      // Pressed against an edge it goes flat on that side and bulges the other way.
      const w = (left + right) / 2 / r, h = (up + down) / 2 / r, sx = w / Math.sqrt(h), sy = h / Math.sqrt(w)
      const cx = b.x + (right - left) / 2, cy = b.y + (down - up) / 2, s = b.size
      b.el.style.transform = `translate(${cx - b.full}px, ${cy - b.full}px)`
      b.glass.style.transform = `matrix(${s * sx * (1 + b.a)}, ${s * b.b}, ${s * b.b}, ${s * sy * (1 - b.a)}, 0, 0)`
      const soft = (v, k) => 1 + (v - 1) * k
      b.label.style.transform = `matrix(${s * soft(sx, .5) * (1 + b.a * .4)}, ${s * b.b * .4}, ${s * b.b * .4}, ${s * soft(sy, .5) * (1 - b.a * .4)}, 0, 0)`
    }
  }
  const tick = now => {
    frame = 0
    const dt = Math.min((now - last) / 1000, .04), n = Math.ceil(dt * 240); last = now; clock += dt
    for (const b of all) if (b.popped !== null) {
      const was = b.popped, p = b.popped += dt
      if (was < .5 && p >= .5) { more.push(b.label.textContent); b.label.textContent = more.shift(); icon(b) }
      b.size = p < .07 ? 1 + .1 * Math.sin(p / .07 * Math.PI / 2) : p < .19 ? 1.1 * (1 - ((p - .07) / .12) ** 3) : p < .5 ? 0 : Math.max(0, settle((p - .5) / .7))
      if (p > 2) { b.popped = null; b.size = 1 }
    }
    for (let i = 0; i < n; i++) step(dt / n)
    put(); go()
  }
  const go = () => { if (!frame && seen && !calm.matches && !document.hidden) frame = requestAnimationFrame(tick) }
  const wake = () => { last = performance.now(); go() }
  size()
  new ResizeObserver(() => { if (screen.clientWidth !== W) size() }).observe(screen)
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; wake() }).observe(mac)
  document.addEventListener('visibilitychange', wake); calm.addEventListener('change', wake)
  const spot = e => { const r = screen.getBoundingClientRect(); return [(e.clientX - r.left) * W / r.width, (e.clientY - r.top) * H / r.height] }
  for (const b of all) {
    b.el.onpointerdown = e => {
      if (calm.matches || b.popped !== null) return
      const [x, y] = spot(e)
      b.el.setPointerCapture(e.pointerId)
      held = { b, x: b.x, y: b.y, dx: b.x - x, dy: b.y - y, from: [e.clientX, e.clientY], at: performance.now(), far: 0 }
    }
    b.el.onpointermove = e => {
      if (held?.b !== b) return
      const [x, y] = spot(e)
      held.x = x + held.dx; held.y = y + held.dy; held.far = Math.max(held.far, Math.hypot(e.clientX - held.from[0], e.clientY - held.from[1]))
    }
    b.el.onpointerup = () => { if (held?.b === b) { if (held.far < 6 && performance.now() - held.at < 400) b.popped = 0; held = null } }
    b.el.onpointercancel = () => { if (held?.b === b) held = null }
  }
}

// The sky: slow folds of light that move faster while you scroll and brighten near the mouse. Without it, the plain gradient shows.
const shader = `precision highp float;
uniform vec2 r, m; uniform float t, on;
void main() {
  vec2 p = gl_FragCoord.xy / r; float wide = min(r.x / r.y, 2.2);
  vec2 a = vec2(p.x * wide, p.y) * 1.5;
  for (int i = 0; i < 3; i++) { float k = float(i); a += (.42 - k * .09) * sin(a.yx * (1.5 + k * .75) + vec2(t * .21 + k, -t * .17 + k * 2.1)); }
  float deep = smoothstep(.15, 1.35, p.x * .72 + (1. - p.y) * .62 + .2 * sin(a.x * 1.4 + a.y));
  float side = smoothstep(.45, 1.5, (1. - p.x) * .7 + (1. - p.y) * .8 + .16 * sin(a.y * 1.8));
  float fold = pow(.5 + .5 * sin(a.x * 2.1 + a.y * 2.7), 3.);
  vec3 c = mix(vec3(.80, .925, 1.), vec3(.55, .795, 1.), side);
  c = mix(c, vec3(.33, .645, 1.), deep * .95);
  vec2 g = (p - vec2(.5, .68)) * vec2(1.5, 1.7), h = (p - m) * vec2(wide, 1.);
  c = mix(c, vec3(.975, .992, 1.), clamp(exp(-dot(g, g) * 3.2) * .8 + fold * .34 * (1. - deep * .55) + on * .34 * exp(-dot(h, h) * 9.), 0., .96));
  c += (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - .5) / 255.;
  gl_FragColor = vec4(c, 1.);
}`
function water(el) {
  const canvas = document.createElement('canvas'), gl = canvas.getContext('webgl', { alpha: false, antialias: false, powerPreference: 'low-power' })
  if (!gl) return null
  const make = (type, text) => { const s = gl.createShader(type); gl.shaderSource(s, text); gl.compileShader(s); gl.attachShader(program, s) }
  const program = gl.createProgram()
  make(gl.VERTEX_SHADER, 'attribute vec2 p; void main() { gl_Position = vec4(p, 0., 1.); }'); make(gl.FRAGMENT_SHADER, shader)
  gl.linkProgram(program)
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null
  gl.useProgram(program); gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer())
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW)
  gl.enableVertexAttribArray(0); gl.bindAttribLocation(program, 0, 'p'); gl.vertexAttribPointer(gl.getAttribLocation(program, 'p'), 2, gl.FLOAT, false, 0, 0)
  const at = Object.fromEntries(['r', 'm', 't', 'on'].map(n => [n, gl.getUniformLocation(program, n)]))
  const me = { el, seen: false, m: [.5, .5], on: 0, draw(t) {
    // It's all soft, so a small picture stretched up looks the same and costs far less.
    const w = Math.ceil(el.clientWidth / 3), h = Math.ceil(el.clientHeight / 3)
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; gl.viewport(0, 0, w, h) }
    gl.uniform2f(at.r, w, h); gl.uniform2f(at.m, ...me.m); gl.uniform1f(at.t, t); gl.uniform1f(at.on, me.on); gl.drawArrays(gl.TRIANGLES, 0, 3)
  } }
  canvas.className = 'water'
  canvas.addEventListener('webglcontextlost', () => { canvas.remove(); me.lost = true })
  me.draw(8); el.prepend(canvas)
  return me
}

// Everything that answers to scrolling shares one loop: the sky, the section edges, and things at different depths.
{
  const skies = $$('section.sky').map(water).filter(Boolean), svg = 'http://www.w3.org/2000/svg', edges = []
  const edge = (el, up) => {
    const s = document.createElementNS(svg, 'svg'), path = document.createElementNS(svg, 'path')
    s.setAttribute('class', up ? 'edge up' : 'edge'); s.setAttribute('viewBox', '0 0 100 90'); s.setAttribute('preserveAspectRatio', 'none'); s.setAttribute('aria-hidden', 'true')
    s.append(path); el.append(s); edges.push({ path, up })
  }
  $$('.hero, .head').forEach(el => edge(el)); $$('.styles, .trust').forEach(el => { edge(el, true); edge(el) })
  const floats = $$('[data-float]').map(el => ({ el, k: +el.dataset.float, loose: el.classList.contains('drop') })), sinks = $$('[data-sink]').map(el => ({ el, k: +el.dataset.sink })), lid = $('.lid')
  let soft = scrollY, speed = 0, bend = 0, vb = 0, clock = 8, last = 0, frame = 0, mouse = null, mx = 0, tall = innerHeight, lidAt = 0, drawn = 0
  const place = el => { let y = 0; for (let e = el; e; e = e.offsetParent) y += e.offsetTop; return y }
  const rest = () => Math.min(34, innerWidth * .03)
  const curve = () => { for (const e of edges) { const h = clamp(rest() + (e.up ? -bend : bend), 0, 84).toFixed(2); e.path.setAttribute('d', `M0 0V${h}Q50 ${-h} 100 ${h}V0Z`) } }
  const layout = () => {
    tall = innerHeight
    floats.forEach(f => { f.at = place(f.el) + f.el.offsetHeight / 2 })
    if (lid) lidAt = place(lid) + lid.offsetHeight / 2
    curve(); go()
  }
  const move = () => {
    const middle = soft + tall / 2, stretch = clamp(speed / 9000, -.14, .14)
    for (const f of floats) {
      const far = f.at - middle
      if (Math.abs(far) > tall * 1.4) continue
      f.el.style.translate = `${f.loose ? (mx * f.k * -34).toFixed(2) : 0}px ${(clamp(far, -tall, tall) * f.k).toFixed(2)}px`
      if (f.loose) f.el.style.scale = `${1 - Math.abs(stretch) * .7} ${1 + Math.abs(stretch)}`
    }
    if (soft < tall * 1.3) for (const s of sinks) s.el.style.translate = `0 ${(Math.max(0, soft) * s.k).toFixed(2)}px`
    if (lid) lid.style.setProperty('--open', smooth((soft + tall * 1.02 - lidAt) / (tall * .42)).toFixed(4))
  }
  const tick = now => {
    frame = 0
    const dt = Math.min((now - last) / 1000, .05) || .016; last = now
    const before = soft
    soft += (scrollY - soft) * (1 - Math.exp(-11 * dt))
    if (Math.abs(scrollY - soft) < .1) soft = scrollY
    speed += ((soft - before) / dt - speed) * (1 - Math.exp(-14 * dt))
    const wasX = mx; mx += ((mouse ? mouse[0] / innerWidth - .5 : 0) - mx) * (1 - Math.exp(-4 * dt))
    for (let i = 0; i < 4; i++) { vb += ((clamp(speed * .016, -34, 46) - bend) * 170 - vb * 8) * dt / 4; bend += vb * dt / 4 }
    if (Math.abs(bend) + Math.abs(vb) > .05) curve()
    if (soft !== before || Math.abs(speed) > 1 || Math.abs(wasX - mx) > .0002) move()
    clock += dt * (1 + Math.min(5, Math.abs(speed) / 420))
    // The sky moves slowly, so half the frames is plenty.
    if (now - drawn > 30) {
      drawn = now
      for (const s of skies) if (s.seen && !s.lost) {
        const r = s.el.getBoundingClientRect(), inside = mouse && mouse[1] > r.top && mouse[1] < r.bottom
        if (inside) { s.m[0] += (mouse[0] / r.width - s.m[0]) * .09; s.m[1] += (1 - (mouse[1] - r.top) / r.height - s.m[1]) * .09 }
        s.on += ((inside ? 1 : 0) - s.on) * .06
        s.draw(clock)
      }
    }
    go()
  }
  const busy = () => skies.some(s => s.seen && !s.lost) || soft !== scrollY || Math.abs(speed) > 1 || Math.abs(bend) + Math.abs(vb) > .05
  const go = () => { if (!frame && !calm.matches && !document.hidden && busy()) frame = requestAnimationFrame(tick) }
  const wake = () => { if (!frame) last = performance.now(); go() }
  const still = () => { if (!calm.matches) { layout(); move(); return wake() } floats.concat(sinks).forEach(f => { f.el.style.translate = f.el.style.scale = '' }); lid?.style.removeProperty('--open'); bend = vb = 0; curve() }
  const watch = new IntersectionObserver(all => { for (const e of all) skies.find(s => s.el === e.target).seen = e.isIntersecting; wake() })
  skies.forEach(s => watch.observe(s.el))
  addEventListener('scroll', wake, { passive: true }); document.addEventListener('visibilitychange', wake)
  addEventListener('pointermove', e => { if (e.pointerType === 'mouse') { mouse = [e.clientX, e.clientY]; if (skies.length) wake() } }, { passive: true })
  document.documentElement.addEventListener('pointerleave', () => { mouse = null })
  new ResizeObserver(still).observe(document.body); addEventListener('resize', still); calm.addEventListener('change', still)
  still()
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

// The newest version and its size, straight from GitHub. Without an answer, the page just doesn't name a version.
(() => {
  const version = document.querySelector('[data-version]'), size = document.querySelector('[data-size]');
  if (!version) return;
  fetch('https://api.github.com/repos/jonahfeinberg/iMutter/releases/latest').then(r => r.ok ? r.json() : null).then(release => {
    const number = /^v?(\d+(?:\.\d+)*)$/.exec(release?.tag_name ?? '')?.[1], file = release?.assets?.find(a => a.name === 'iMutter.zip');
    if (number) version.textContent = ' ' + number;
    if (size && file?.size) size.textContent = Math.round(file.size / 1048576) + ' MB';
  }).catch(() => {});
})();
