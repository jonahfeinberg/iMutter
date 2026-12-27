const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)]
const calm = matchMedia('(prefers-reduced-motion: reduce)')

// Menu on small screens
const menu = $('.menu'), nav = $('#nav')
const setMenu = open => { nav.classList.toggle('open', open); menu.setAttribute('aria-expanded', open) }
menu.onclick = () => setMenu(!nav.classList.contains('open'))
nav.onclick = e => { if (e.target.closest('a')) setMenu(false) }
addEventListener('keydown', e => { if (e.key === 'Escape' && nav.classList.contains('open')) { setMenu(false); menu.focus() } })
addEventListener('click', e => { if (!e.target.closest('.top')) setMenu(false) })

function choices(box, pick) {
  const buttons = $$('button', box)
  box.hidden = false
  const set = i => buttons.forEach((b, n) => b.setAttribute('aria-pressed', n === i))
  buttons.forEach((b, i) => b.onclick = () => { set(i); pick(i) })
  return set
}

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
  const still = $('.still', el), bubble = document.createElement('div'), tries = $('.tries'), pause = $('.pause')
  let words = [], plan, at = 0, t = 0, last = 0, seen = true, paused = false, frame = 0, spot = null, back = null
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
    bubble.style.transform = `translate(${bx - d / 2}px, ${by - d / 2 + lift}px) scale(${grow}) scale(${1 + speed + wob}, ${1 - speed - wob}) `
    bubble.style.borderRadius = `${50 + 3 * Math.sin(turn / 40)}% ${50 - 3 * Math.sin(turn / 40)}% ${50 + 3 * Math.cos(turn / 50)}% ${50 - 3 * Math.cos(turn / 50)}% / 50% 52% 48% 50%`
  }

  function next(i, isPicked) {
    back = spot; at = i; build(); t = 0
    if (!isPicked) set(i)
  }
  function tick(now) {
    frame = 0
    const dt = Math.min((now - last) / 1000, .05); last = now; t += dt
    if (t > plan.stop) next((at + 1) % scenes.length)
    draw(); run()
  }
  function run() { if (!frame && seen && !paused && !calm.matches && !document.hidden) frame = requestAnimationFrame(tick) }
  function start() { last = performance.now(); run() }
  // Without motion, show the finished sentence.
  function hold() { if (calm.matches || paused) { if (calm.matches) t = plan.go + plan.glide + 2; draw() } }

  const set = choices($('.segments', tries), i => { next(i, true); hold(); start() })
  tries.hidden = false
  const label = () => { pause.textContent = paused ? 'Play' : 'Pause'; pause.hidden = calm.matches }
  pause.onclick = () => { paused = !paused; label(); start() }
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; start() }).observe(el)
  document.addEventListener('visibilitychange', start)
  calm.addEventListener('change', () => { label(); hold(); start() })
  let width = 0
  new ResizeObserver(() => { if (el.clientWidth !== width) { width = el.clientWidth; back = null; if (t < .8) t = .8; build(); draw() } }).observe(el)
  build(); width = el.clientWidth; label(); hold(); draw(); start()
  // For checking single moments: imutterShow(1, 2.4)
  window.imutterShow = (i, s) => { paused = true; back = null; label(); at = i; set(i); build(); t = s; draw() }
}
if ($('[data-show]')) show($('[data-show]'))

const style = $('[data-style]')
if (style) choices($('.segments', style), i => {
  style.classList.toggle('mail', i === 1)
  $('.me', style).textContent = i ? 'Hey Maya! I’m running late, so don’t wait for me. Can you meet at 7:30 PM instead? I think Sam’s coming too.' : 'hey maya! im running late so dont wait for me. can you meet at 7:30pm instead? i think sams coming too'
})

const look = $('[data-look]')
if (look) {
  const pages = [
    ['writing-style', 'Show it how you text, email and write everything else.', 'iMutter’s Writing style settings, with a sentence to retype in your own style.'],
    ['talking', 'Decide when words show up, and what your voice can change.', 'iMutter’s Talking settings, with switches for fixing as you go and editing by voice.'],
    ['bubble', 'Move the bubble, make it bigger, or hide it.', 'iMutter’s Bubble settings, with choices for its glass, corner and size.'],
    ['sounds', 'Pick from 20 sounds, each with its own volume.', 'iMutter’s Sounds settings, with a list of soft and bright sounds.'],
  ]
  const img = $('img', look)
  choices($('.segments', look), i => { img.src = `img/${pages[i][0]}.webp`; img.alt = pages[i][2]; $('.caption', look).textContent = pages[i][1] })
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
