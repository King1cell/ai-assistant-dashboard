// Ego Lite opens the linked profile in its own tab. No access to messages or account storage.
const { writeFile } = await import("node:fs/promises")
const { createHash } = await import("node:crypto")
const { address, service, profile } = input.destination
const maxBytes = 8 * 1024 * 1024

async function dots(page) {
    const waitUntilClickable = async q => {
        await page.waitForFunction(selector => {
            const e = document.querySelector(selector)
            if (!e) return false
            const r = e.getBoundingClientRect()
            return r.width > 0 && e.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2))
        }, q, {timeout:8000})
        await page.snapshot()
    }
    const avatar = '.reply-chain-room-avatar [style*="background-image"]'
    const open = 'button[aria-label$="의 프로필 열기"],button[aria-label^="Open profile for "],button[aria-label^="Open "][aria-label$=" profile"]'
    const instructions = 'button[aria-label="지침"],button[aria-label="Instructions"]'
    const field = 'textarea[aria-label="사용자 지정 지침"],textarea[aria-label="Custom instructions"]'
    await page.waitForFunction(sel => !!document.querySelector("article[data-message-id]") && !!document.querySelector(sel), open + ',' + avatar, {timeout: 10000})
    await page.snapshot()
    if (await page.evaluate(sel => !!document.querySelector(sel), open)) await page.click(open)
    await page.waitForSelector(avatar, {timeout: 8000})
    await page.waitForFunction(() => {
        const element = document.querySelector('[aria-label="dot 패널"],[aria-label="Dot panel"]')
        if (!element) return false
        for (let node = element; node; node = node.parentElement) {
            if (node.getAnimations().some(a => a.playState==="running" && a.effect.getTiming().iterations !== Infinity)) return false
        }
        return true
    }, undefined, {timeout:5000})
    await page.snapshot()
    const {name, asset} = await page.evaluate(sel => {
        const sheets = [...document.querySelectorAll(sel)].filter(e => e.getClientRects().length)
        if (sheets.length !== 1) throw Error("No unique Dot")
        const sprite = sheets[0]
        const name = document.title.trim()
        if (!name || ![...document.querySelectorAll("button[aria-label]")].some(b => {
            const label = b.getAttribute("aria-label")
            return label.includes(name) && /프로필 닫기|close .*profile/i.test(label)
        })) throw Error("Wrong Dot")
        return {name, asset: sprite.style.backgroundImage.match(/^url\("([^"]+)"\)$/)?.[1]}
    }, avatar)
    // Inactive tabs can remain mounted with inert controls. Check the selected tab.
    const custom = await page.evaluate(() => {
        const buttons = [...document.querySelectorAll('[aria-label="dot 패널"] button,[aria-label="Dot panel"] button')]
            .filter(b => /^(맞춤 설정|Customize|Customization)$/.test(b.innerText.trim()) && !b.closest("[inert]"))
        if (buttons.length !== 1) throw Error("Customization unavailable")
        return { label:buttons[0].innerText.trim(), selected:buttons[0].getAttribute("aria-pressed")==="true" }
    })
    if (!custom.selected) await page.click('loc=role:button[name="' + custom.label + '"]')
    await waitUntilClickable(instructions)
    await page.click(instructions)
    await page.waitForFunction(q=>!!document.querySelector(q), field, {timeout: 5000})
    const value = await page.evaluate(sel => {
        const fields = document.querySelectorAll(sel)
        if (fields.length !== 1 || fields[0].disabled) throw Error("Invalid instructions")
        return fields[0].value
    }, field)
    const u = new URL(asset)
    if (u.protocol !== "https:" || u.username || u.password || u.port ||
        !(u.hostname.endsWith(".oaiusercontent.com") || u.hostname.endsWith(".oaistatic.com") ||
          u.hostname === "chatgpt.com")) throw Error("Unexpected avatar host")
    const response = await fetch(u, {credentials:"omit", redirect:"error", signal:AbortSignal.timeout(12000)})
    if (!response.ok || !response.headers.get("content-type")?.startsWith("image/")) throw Error("Avatar unavailable")
    const parts = []
    let total = 0
    for await (const chunk of response.body) {
        total += chunk.length
        if (total > maxBytes) throw Error("Oversize")
        parts.push(chunk)
    }
    return {name, instructions:value, bytes:Buffer.concat(parts), video:false}
}

async function muse(page) {
    const panel = 'button[aria-label="ID"],button[aria-label="Identity"]'
    const media = '[aria-label="Muse 아바타"],[aria-label="Muse avatar"]'
    await page.waitForSelector(panel, {timeout: 10000})
    await page.snapshot()
    const readID = () => {
        const cards = [...document.querySelectorAll("h3")].filter(el =>
            !el.closest("[data-message-role]") && el.getClientRects().length &&
            el.parentElement.querySelector("p[title]") && document.title.endsWith("— " + el.innerText.trim()))
        if (cards.length !== 1) return null
        const node = cards[0]
        return {name:node.innerText.trim(), instructions:node.parentElement.querySelector("p[title]").title}
    }
    if (!await page.evaluate(readID)) await page.click(panel)
    await page.waitForFunction(readID, undefined, {timeout:6000})
    const identity = await page.evaluate(readID)
    await page.waitForFunction(sel => [...document.querySelectorAll(sel)].some(e =>
        e.getClientRects().length && (e.querySelector("video")?.currentSrc || e.querySelector("img")?.naturalWidth)), media, {timeout:10000})
    const avatar = await page.evaluate(async ({media, maxBytes}) => {
        const root = [...document.querySelectorAll(media)].find(e=>e.getClientRects().length)
        const node = root.querySelector("video[src],video:has(source)") || root.querySelector("img")
        const u = new URL(node.currentSrc)
        if (u.origin !== location.origin || !["https:", "blob:"].includes(u.protocol)) throw Error("Unrelated media")
        const blob = await (await fetch(u.href, {redirect:"error",signal:AbortSignal.timeout(10000)})).blob()
        if (blob.size > maxBytes || !/^(image|video)\//.test(blob.type)) throw Error("Invalid avatar")
        const data = await new Promise((resolve,reject) => {
            const reader = new FileReader()
            reader.onload = () => resolve(reader.result.split(",")[1])
            reader.onerror = reject
            reader.readAsDataURL(blob)
        })
        return {data, video:blob.type.startsWith("video/")}
    }, {media, maxBytes})
    return {...identity, bytes:Buffer.from(avatar.data,"base64"), video:avatar.video}
}

async function readProfile() {
    if (!["dots","muse"].includes(service) || (service==="muse" && !profile)) throw Error("Unsupported")
    const options = {}
    if (profile) {
        const matches = (await profiles()).filter(p=>p.name===profile)
        if (matches.length !== 1) throw Error("No unique profile")
        options.profileId = matches[0].id
    }
    const task = await createTaskSpace(input.task, options)
    const page = task.page("p1")
    await page.goto(address)
    if (await page.url() !== new URL(address).href) throw Error("Redirect")
    const {name, instructions, bytes, video} = await (service === "dots" ? dots(page) : muse(page))
    if (await page.url() !== new URL(address).href || !name || !bytes.length ||
        Buffer.byteLength(instructions) > 32768) throw Error("Incomplete")
    const digest = createHash("sha256").update(bytes).digest("hex")
    if (digest !== input.after) await writeFile(input.profilePath,bytes,{flag:"wx",mode:0o600})
    return {status:"read", profile:{name, instructions, digest, video}}
}

let receipt
try { receipt = await readProfile() }
catch { receipt = {status:"blocked"} }
console.log("DASHBOARD_RESULT " + Buffer.from(JSON.stringify(receipt)).toString("base64"))
