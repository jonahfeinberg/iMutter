const still = matchMedia("(prefers-reduced-motion: reduce)").matches, $ = (s, e = document) => e.querySelector(s), $$ = (s, e = document) => [...e.querySelectorAll(s)]
const wait = ms => new Promise(r => setTimeout(r, still ? 0 : ms)), mix = (a, b, t) => a + (b - a) * t, soft = x => { x = Math.min(1, Math.max(0, x)); return x * x * x * (x * (x * 6 - 15) + 10) }

// Menu on small screens
const menu = $(".menu"), nav = $("#nav"), setMenu = open => { nav.classList.toggle("open", open); menu.setAttribute("aria-expanded", open) }
menu.onclick = () => setMenu(!nav.classList.contains("open"))
nav.onclick = e => { if (e.target.closest("a")) setMenu(false) }
addEventListener("keydown", e => { if (e.key === "Escape" && nav.classList.contains("open")) { setMenu(false); menu.focus() } })
addEventListener("click", e => { if (!e.target.closest(".top")) setMenu(false) })

// The black shape from the app: one outline, four bars, and words. It moves between the empty .slot boxes as you scroll.
document.body.insertAdjacentHTML("beforeend", '<svg class="shape" aria-hidden="true"><path/><g fill="#fff"><rect/><rect/><rect/><rect/></g></svg><div class="words off" aria-hidden="true"></div>')
const path = $(".shape path"), rects = $$(".shape rect"), words = $(".words"), stops = $$(".slot, [data-full]")
let voice = 0, talking = false, now = null, at = null, last = 0, place = null, out = 0, speed = 0, shy = false

// How far down the page we are, counted in stops. At 1.5, the shape is halfway between stops 1 and 2.
const progress = () => stops.slice(1).reduce((f, s) => f + soft((innerHeight * .64 - (s.closest(".reach, section") ?? s).getBoundingClientRect().top) / (innerHeight * .44)), 0)
// Gliding to the next stop would cover something on the way, so it slides away and comes back out there instead.
const hops = i => stops[i + 1] && !stops[i + 1].hasAttribute("data-full") && (innerWidth <= 820 || document.body.classList.contains("read") || !!$(".wide", stops[i].closest("section")))
const lift = (s, h) => s.dataset.talk ? h * (h > 300 ? .13 : .2) : 0
function box(s) {
  const W = innerWidth, H = innerHeight
  if (s.hasAttribute("data-full")) return { w: W + 140, h: H + 160, y: H / 2, b: 0 }
  const r = s.getBoundingClientRect(); return { w: W - r.left, h: r.height, y: r.top + r.height / 2, b: r.height > 300 ? 1 : .5 }
}
function outline(W, { w, h, y }) {
  const base = Math.min(Math.max(W * .031, 24), 46), r = Math.min(base, w * .4), R = Math.min(base * 1.7, h / 2, w * .5), x = W - w, a = y - h / 2, b = y + h / 2, k = .36
  // Corners ease into the straight parts, so there's no visible place where they start.
  return `M${W + 2} ${a - r}C${W + 2} ${a - r * k} ${W - r * k} ${a} ${W - r} ${a}L${x + R} ${a}C${x + R * k} ${a} ${x} ${a + R * k} ${x} ${a + R}L${x} ${b - R}C${x} ${b - R * k} ${x + R * k} ${b} ${x + R} ${b}L${W - r} ${b}C${W - r * k} ${b} ${W + 2} ${b + r * k} ${W + 2} ${b + r}Z`
}
function frame(t) {
  requestAnimationFrame(frame)
  const dt = Math.min(.05, (t - last) / 1000 || .016); last = t
  const want = progress(); now = now === null || still ? want : mix(now, want, 1 - Math.exp(-dt * 11))
  const k = Math.min(stops.length - 1, Math.floor(now + .0005)), goal = hops(k) ? Math.round(now) : now
  const crossing = at !== null && stops.some((_, n) => hops(n) && (at - n - .5) * (goal - n - .5) < 0)
  if (at === null || !crossing) at = goal
  else if (place) { turn++; talking = false; words.classList.add("off"); place = null }
  // A soft spring slides it in and out.
  const aim = crossing || shy ? 0 : 1; speed += ((aim - out) * 170 - speed * 26) * dt; out = still ? aim : Math.max(0, out + speed * dt)
  if (crossing && out < .015) { at = goal; speed = 0 }
  const i = Math.floor(at + .0005), q = Math.min(1, Math.max(0, at - i)), here = stops[i], there = stops[Math.min(stops.length - 1, i + 1)], a = box(here), b = box(there), W = innerWidth
  const s = { w: mix(a.w, b.w, q) * out, h: mix(a.h, b.h, q), y: mix(a.y, b.y, q), b: mix(a.b, b.b, q) }
  const next = stops[Math.round(at)]; if (next !== place && !crossing) { place = next; perform(next.dataset.talk, next) }
  voice += (talking - voice) * (1 - Math.exp(-dt * (talking ? 9 : 5)))
  path.setAttribute("d", s.w < 1 ? "" : outline(W, s))
  const small = W <= 820, size = Math.min(W * .1, 132) * s.b * (small ? 1.5 : 1), thick = size * .15, cx = W - (s.w - 4) / 2
  const cy = s.y - mix(lift(here, a.h), lift(there, b.h), q), show = Math.min(1, s.w / 90)
  rects.forEach((q, n) => {
    const c = t / 1000, wave = .5 + .5 * Math.sin(c * [7.1, 8.3, 6.4, 9][n] + n * 1.7) * Math.sin(c * [2.3, 1.7, 2.9, 2.1][n] + n), calm = .19 + .05 * Math.sin(c * 1.6 + n * .8), v = Math.max(thick, size * mix(calm, .2 + wave * [.5, .8, .72, .46][n], still ? 0 : voice))
    q.setAttribute("x", cx + (n - 1.5) * thick * 2 - thick / 2); q.setAttribute("y", cy - v / 2); q.setAttribute("width", thick); q.setAttribute("height", v); q.setAttribute("rx", thick / 2); q.setAttribute("opacity", show)
  })
  words.style.transform = `translate(${cx}px,${s.y + s.h * .17}px) translate(-50%,-50%)`; words.style.visibility = s.w < next.offsetWidth * .72 ? "hidden" : ""
}

// Puts a phrase in the shape. The whole phrase is laid out first, so nothing moves as the words show up. "~" marks words that get taken back.
let turn = 0
async function lay(text, slot, mine) {
  words.classList.add("off"); await wait(400); if (mine != turn) return null
  words.style.width = slot.offsetWidth * .8 + "px"; words.style.fontSize = slot.offsetHeight > 300 ? "clamp(19px,2vw,31px)" : "clamp(17px,1.6vw,24px)"
  words.replaceChildren(...text.split(" ").map(w => { const s = document.createElement("span"); s.textContent = w.replace("~", "") + " "; if (w[0] == "~") s.dataset.no = 1; return s }))
  words.classList.remove("off"); words.offsetWidth
  return $$("span", words)
}
// How long a word takes to say, and how long people wait after it. Little words go by fast, and the last word before a pause gets stretched.
const quick = new Set("a an the to at in of and i i’m i’ll it we you can be us let’s".split(" "))
function pace(word, isLast) {
  const w = word.trim().toLowerCase(), bare = w.replace(/[,.?!]/g, ""), beats = Math.max(1, (bare.replace(/(?<=[^l])e$/, "").match(/[aeiouy]+/g) ?? []).length), ends = /[,.?!]$/.test(w)
  const time = quick.has(bare) ? 150 : bare == "um" ? 420 : 130 + beats * 135 + (ends || isLast ? 70 : 0)
  return [time, /[.?!]$/.test(w) ? 600 : !ends ? 0 : bare == "um" ? 380 : bare == "wait" || bare == "no" ? 260 : 340]
}
async function say(text, slot, mine) {
  const all = await lay(text, slot, mine); if (!all) return false
  for (const s of all) {
    if (mine != turn) return false
    const [time, rest] = pace(s.textContent, s == all.at(-1))
    talking = true; s.classList.add("on"); await wait(time)
    if (rest && mine == turn) { talking = false; await wait(rest) }
  }
  if (mine != turn) return false
  // It waits for a bit of quiet before it does anything, like the app.
  talking = false; await wait(700); if (mine != turn) return false
  for (const s of all) if (s.dataset.no) { s.classList.add("no"); await wait(70) }
  return mine == turn
}

const typed = $(".typed div"), caret = () => document.createElement("i"), tabs = $(".tabs"), views = $$(".views div")
const go = n => { tabs.style.setProperty("--on", n); views.forEach((v, i) => v.classList.toggle("on", i == n)); tabs.lastElementChild.classList.toggle("gone", n != 2) }
const lines = [["~um, let’s meet ~tuesday, ~wait, ~i ~meant thursday", "Let’s meet Thursday."], ["can you grab ~two, ~no, ~wait, three lemons", "Can you grab three lemons?"], ["~i ~can’t ~come, ~scratch ~that, i’ll be there at eight", "I’ll be there at 8."]]
const orders = [["Go to the tab about pizza", 1], ["New tab", 2], ["Go to the tab about whales", 0]]
// A real run of iMutter, with its real times.
const run = [.36, .64, 1.09, 1.09, 1.54, 2.12, 2.42, 2.42, 2.85], done = 3.1
async function replay(slot, mine) {
  const text = $(".replay .out"), time = $(".replay .time"); text.classList.add("off")
  const all = await lay("We need paper and tape. Change tape to glue", slot, mine); if (!all) return
  const start = performance.now(); talking = true
  await new Promise(end => (function step() {
    if (mine != turn) return end()
    const t = still ? done : Math.min(done, (performance.now() - start) / 1000)
    all.forEach((s, i) => run[i] <= t && s.classList.add("on")); time.textContent = t.toFixed(1) + " s"; if (t > 2.95) talking = false
    t < done ? requestAnimationFrame(step) : end()
  })())
  if (mine == turn) text.classList.remove("off")
}
async function perform(kind, slot) {
  const mine = ++turn; talking = false; shy = false; words.classList.add("off"); if (!kind) return
  if (kind == "replay") return replay(slot, mine)
  for (let i = 0; mine == turn; i++) {
    if (kind == "hero") {
      const [raw, clean] = lines[i % 3]; if (!await say(raw, slot, mine)) return
      typed.classList.add("off"); await wait(450); if (mine != turn) return
      const all = clean.split(" "); typed.classList.remove("off")
      typed.replaceChildren(...all.map((w, n) => { const s = document.createElement("span"); s.textContent = w + (n < all.length - 1 ? " " : ""); s.style.animationDelay = n * .07 + "s"; return s }), caret())
      if (still) return; await wait(3000)
    } else if (kind == "do") {
      const [t, n] = orders[i % 3]; if (!await say(t, slot, mine)) return; await wait(90); if (mine != turn) return
      go(n); if (still) return; await wait(2100)
    } else { if (!await say(kind, slot, mine) || still || slot.matches(".pool, .head *")) return; await wait(4200) }
  }
}
typed?.append(lines[2][1], caret())
if (stops.length) requestAnimationFrame(frame)
$(".replay button")?.addEventListener("click", () => perform("replay", $(".slot[data-talk=replay]")))

// Click the shape to make it slide away and back.
const pool = $(".pool"), hellos = ["hi!", "um, hello again", "okay, last one", "just kidding"]
if (pool) { let line = 0; pool.onclick = async () => {
  const mine = ++turn; talking = false; words.classList.add("off"); shy = true; line = (line + 1) % hellos.length
  await wait(620); if (mine == turn) perform(pool.dataset.talk = hellos[line], pool)
} }

// The settings window floats in front of the page, so it moves a little faster than what's next to it.
const floats = $$(".yours img")
if (floats.length && !still) {
  let y = null, before = 0
  const float = t => {
    requestAnimationFrame(float)
    const dt = Math.min(.05, (t - before) / 1000 || .016), r = floats[0].parentElement.getBoundingClientRect(), H = innerHeight; before = t
    if (r.bottom < -200 || r.top > H + 200) { y = null; return }
    // 1 when it's just coming in at the bottom, 0 in the middle, and -1 when it's leaving at the top.
    const far = Math.max(-1, Math.min(1, (r.top + r.height / 2 - H / 2) / ((H + r.height) / 2))), want = far * (innerWidth <= 820 ? 22 : Math.min(H * .1, 84))
    y = y === null ? want : mix(y, want, 1 - Math.exp(-dt * 12))
    floats.forEach(e => e.style.transform = `translate3d(0,${y.toFixed(2)}px,0)`)
  }
  requestAnimationFrame(float)
}

// Things that play once, the first time they're on screen.
const seen = new IntersectionObserver(all => all.forEach(e => { if (e.isIntersecting) { e.target.classList.add("in"); seen.unobserve(e.target) } }), { threshold: .45 })
$$("[data-in], .bars").forEach(e => seen.observe(e))

// Marks the section being read.
const links = $$(".contents a")
if (links.length) {
  const heads = links.map(a => document.getElementById(a.hash.slice(1)))
  const mark = () => {
    const end = innerHeight + scrollY >= document.documentElement.scrollHeight - 4, on = end ? heads.length - 1 : heads.findLastIndex(h => h.getBoundingClientRect().top < innerHeight * .3)
    links.forEach((a, i) => i === Math.max(0, on) ? a.setAttribute("aria-current", "true") : a.removeAttribute("aria-current"))
  }
  addEventListener("scroll", mark, { passive: true }); addEventListener("resize", mark); mark()
}

const sounds = $("[data-sounds]")
if (sounds) {
  let playing = [], timer
  const stop = () => { clearTimeout(timer); playing.forEach(a => a.pause()); playing = []; $$(".on", sounds).forEach(b => b.classList.remove("on")) }
  sounds.onclick = async e => {
    const b = e.target.closest("button")
    if (!b) return
    stop()
    const pair = ["start", "stop"].map(x => Object.assign(new Audio(`sounds/${b.dataset.s}-${x}.m4a`), { volume: .5 }))
    playing = pair
    b.classList.add("on")
    $(".status", sounds).textContent = ""
    pair[0].onended = () => { timer = setTimeout(() => pair[1].play(), 350) }
    pair[1].onended = () => { if (playing === pair) stop() }
    try { await pair[0].play() } catch (err) { if (playing === pair && err.name !== "AbortError") { stop(); $(".status", sounds).textContent = "That sound didn’t load. Try again in a moment." } }
  }
}

// The newest version and the sizes, straight from GitHub. Without an answer, the page just doesn't name a version.
const version = $("[data-version]")
if (version) fetch("https://api.github.com/repos/jonahfeinberg/iMutter/releases/latest").then(r => r.ok ? r.json() : null).then(release => {
  const number = /^v?(\d+(?:\.\d+)*)$/.exec(release?.tag_name ?? "")?.[1]
  if (number) version.textContent = " " + number
  $$("[data-size]").forEach(size => { const file = release?.assets?.find(a => a.name === size.dataset.size); if (file?.size) size.textContent = Math.round(file.size / 1048576) + " MB" })
}).catch(() => {})
