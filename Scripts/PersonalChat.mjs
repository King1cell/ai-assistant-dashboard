// Runs in Ego Lite. The app supplies input through stdin. Only the scoped result is returned.
const { setTimeout: delay } = await import("node:timers/promises")
const { createHash } = await import("node:crypto")
const { destination, text, source, after } = input
const { service, profile, address } = destination
const sending = typeof text === "string"
const hash = value => createHash("sha256").update(value).digest("hex")
const normalized = value => value.normalize("NFC").replace(/\s+/g, " ").trim()
const allowed = new URL(address)
const blocked = { status: "blocked" }
const unknown = { status: "uncertain" }
let attempted = false

// Page context. Never return HTML, storage, account state or transport credentials.
function readPage({ service, expected, bulletin }) {
    if (location.origin + location.pathname !== expected) throw Error("Conversation changed")
    const muse = service === "muse"
    const selector = muse ? "[data-message-id][data-message-role]" :
        service === "dots" ? "article[data-message-id]" : "[data-testid=assistant-message]"
    return [...document.querySelectorAll(selector)].map(node => {
        let id = node.dataset.messageId
        let author, content
        if (muse) {
            author = node.dataset.messageRole
            content = author === "assistant" ? node.querySelector("[data-hatch-assistant-message-body]") :
                node.querySelector(".hatch-chat-groupable-bubble")
        } else if (service === "dots") {
            author = node.hasAttribute("data-dot-message") ? "assistant" : "user"
            content = node.querySelector(".message-body [data-selected-text-overlay-target]") ||
                node.querySelector(".message-body")
        } else {
            author = "assistant"
            id = node.closest("[data-message-id],[data-uuid]")?.dataset.messageId ||
                node.closest("[data-uuid]")?.dataset.uuid
            content = node
        }
        const busy = !!node.querySelector('[aria-busy=true],[data-hatch-markdown-streaming=true],[data-is-streaming=true]') ||
            node.matches('[aria-busy=true],[data-is-streaming=true]')
        // Muse includes a separate accessible speaker label inside the user bubble.
        const paragraphs = muse && author === "user" ? [...node.querySelectorAll(".hatch-chat-groupable-bubble p[dir=auto]")] : []
        let body = paragraphs.length ? paragraphs.map(p => p.innerText).join("\n").trim() : content?.innerText?.trim() || ""
        if (muse && author === "user" && !body) {
            // Some shared links only appear in the accessible message label.
            body = node.innerText.replace(/^(사용자 메시지|User message|나|You):\s*/i, "").trim()
        }
        const links = muse && bulletin ? [...node.querySelectorAll("a[href]")]
            .filter(link => /^https:\/\/([\w-]+\.)?(instagram\.com|threads\.(com|net))\//i.test(link.href))
            .map(link => link.href).filter(url => !body.includes(url)) : []
        return { id, author, text: [body, ...links].filter(Boolean).join("\n"), busy }
    }).filter(row => row.id && ["user", "assistant"].includes(row.author))
}

// Only a human reply to the dot's exact question can authorize this handoff.
// Return no other chat content to the caller.
async function dotConfirmation(page, expected) {
    const pair = await page.evaluate(expected => {
        if (location.href !== expected) return null
        const rows = [...document.querySelectorAll("article[data-message-id]")]
        const index = rows.findLastIndex(row => !row.hasAttribute("data-dot-message"))
        if (index < 1) return null
        const reply = rows[index], question = rows[index - 1]
        if (!question.hasAttribute("data-dot-message") ||
            !["나", "You", "Me"].includes(reply.dataset.dotQuoteAuthor)) return null
        const text = row => (row.querySelector(".message-body [data-selected-text-overlay-target]") ||
            row.querySelector(".message-body"))?.innerText?.trim()
        if (!/^(확인|네|응|좋아|보내|보내\s*줘|yes|send)[.!]?$/iu.test(text(reply))) return null
        const time = row => Date.parse(row.querySelector("time[datetime]")?.dateTime) / 1000
        return { id: reply.dataset.messageId, text: text(question), questionTime: time(question), replyTime: time(reply) }
    }, expected)
    if (!pair?.id || !pair.text || !pair.questionTime || !pair.replyTime ||
        hash([address, profile, normalized(pair.text)].join("\0")) !== after) return blocked
    return { status: "read", confirmation: {
        id: hash(pair.id), questionTime: pair.questionTime, replyTime: pair.replyTime
    } }
}

async function perform() {
    let options = {}
    if (profile) {
        const matches = (await profiles()).filter(p => p.name === profile)
        if (matches.length !== 1) return blocked
        options = { profileId: matches[0].id }
    }
    const task = await createTaskSpace(input.task, options)
    const page = task.page("p1")
    const muse = service === "muse"
    const box = muse ? "textarea[data-hatch-composer-prehydration-input]" :
        '[role="textbox"][contenteditable="true"][aria-label="메시지"],[role="textbox"][contenteditable="true"][aria-label="Message"]'
    const button = 'button[aria-label="보내기"],button[aria-label="Send"]'
    let expected = allowed.origin + allowed.pathname
    await page.goto(allowed.href)
    const item = muse ? "[data-message-id][data-message-role]" :
        service === "dots" ? "article[data-message-id]" : "[data-testid=assistant-message]"
    await page.waitForFunction(q => !!document.querySelector(q), item, { timeout: 15000 })
    await page.snapshot()
    if (source === "dot-confirmation") {
        if (service !== "dots" || sending || !profile || !after) return blocked
        return dotConfirmation(page, expected)
    }
    if ((source === "instagram" || source === "shared.instagram") && muse) {
        await page.waitForFunction(() => [...document.querySelectorAll('[data-testid="hatch-thread-row"]')]
            .some(row => /Instagram/.test(row.innerText) && /읽기 전용|read.only/i.test(row.innerText)), undefined, {timeout: 9000})
        await page.snapshot()
        const target = await page.evaluate(() => {
            const rows = [...document.querySelectorAll('[data-testid="hatch-thread-row"]')]
            const matches = rows.filter(row => /Instagram/.test(row.innerText) &&
                /읽기 전용|read.only/i.test(row.innerText))
            if (matches.length !== 1) return -1
            return rows.indexOf(matches[0])
        })
        if (target < 0) return blocked
        await page.click('loc=css:[data-testid="hatch-thread-row"] >> nth=' + target)
        await page.waitForFunction(() => /\/thread\//.test(location.pathname) &&
            !!document.querySelector('[data-message-role]') &&
            /Instagram/.test(document.querySelector('[data-testid="hatch-thread-row"][aria-current="page"]')?.innerText || ""),
            undefined, { timeout: 12000 })
        const channel = new URL(await page.url())
        if (channel.origin !== allowed.origin) return blocked
        expected = channel.origin + channel.pathname
    }
    const read = () => page.evaluate(readPage, { service, expected, bulletin: !sending && source !== "receipt" })
    await page.waitForFunction(q => [...document.querySelectorAll(q)].some(e => e.innerText.trim().length > 0 &&
        !e.querySelector('[aria-busy=true]')), item, {timeout: 8000})
    let before = await read()
    if (!sending && source === "instagram") {
        // The shared inbox can show loading rows before an already saved message.
        // Re-read this same thread only. Never move the cursor past an unfinished row.
        for (const ms of [200, 400, 800]) {
            const busy = before.findIndex(row => row.busy)
            if (busy < 0 || (after && before.slice(0, busy).some(row => hash(row.id) === after))) break
            await delay(ms)
            before = await read()
        }
    }
    if (!before.length) return blocked
    if (!sending && muse && (source === "shared.muse" || source === "shared.instagram")) {
        // Read only post links shared by the user. This view never advances a feed cursor.
        const posts = new Set()
        const pattern = /https:\/\/(?:www\.|m\.)?(?:instagram\.com\/(?:p|reels?)\/[\w-]+|threads\.(?:net|com)\/@[\w.]+\/post\/[\w-]+)(?=[/?#\s)\]>,]|$)/gi
        for (const row of before.reverse()) {
            if (row.author !== "user") continue
            for (const match of row.text.matchAll(pattern)) posts.add(match[0])
        }
        return { status: "read", posts: [...posts] }
    }
    if (!sending && source === "receipt") {
        // A read-only lookup can propose an answer, never send a second turn.
        function candidate(rows) {
            const matches = rows.filter(row => row.author === "user" &&
                hash([address, profile || "", normalized(row.text)].join("\0")) === after)
            if (matches.length !== 1) return ""
            const replies = []
            for (const row of rows.slice(rows.indexOf(matches[0]) + 1)) {
                if (row.author === "user") break
                if (row.busy) return ""
                if (row.text) replies.push(row.text)
            }
            return replies.join("\n\n")
        }
        const answer = candidate(before)
        if (!answer) return unknown
        await delay(2500)
        return candidate(await read()) === answer ? { status: "received", answer } : unknown
    }
    if (!sending) {
        const rows = []
        for (const row of before) {
            if (row.busy) break
            rows.push({ id: hash(row.id), author: row.author, text: row.text })
        }
        if (!rows.length) return blocked
        if (!after) return { status: "read", messages: [{ ...rows.at(-1), text: "" }] }
        const position = rows.findIndex(row => row.id === after)
        if (position === -1) return blocked
        return { status: "read", messages: rows.slice(position + 1, position + 11) }
    }

    if (!["dots", "muse"].includes(service) || before.at(-1).busy) return blocked
    const inspect = () => page.evaluate(({ box, expected }) => {
        const fields = [...document.querySelectorAll(box)].filter(node => node.getClientRects().length)
        if (location.origin + location.pathname !== expected || fields.length !== 1 ||
            fields[0].disabled || fields[0].readOnly || document.querySelector('[role="dialog"][aria-modal="true"]')) return null
        if (document.querySelector('[data-testid="hatch-thread-row"][aria-current="page"]')
            ?.innerText.match(/읽기 전용|read.only/i)) return null
        return fields[0].value ?? fields[0].innerText
    }, { box, expected })
    if ((await inspect())?.trim() !== "") return blocked
    if (muse) await page.fill(box, text)
    else {
        await page.click(box)
        await page.keyboard.insertText(text)
    }
    await page.waitForFunction(q => [...document.querySelectorAll(q)].some(b => !b.disabled && b.getClientRects().length),
        button, { timeout: 4500 })
    await page.snapshot()
    if (normalized(await inspect() ?? "") !== normalized(text)) return blocked
    const seen = new Set(before.map(row => row.id))
    if ((await read()).at(-1)?.id !== before.at(-1).id) return blocked
    attempted = true
    await page.click(button)
    const end = Date.now() + 74000
    let candidate = "", since = 0
    while (Date.now() < end) {
        await delay(500)
        const messages = await read()
        const index = messages.findIndex(row => !seen.has(row.id) && row.author === "user" &&
            normalized(row.text) === normalized(text))
        if (index < 0) continue
        const following = messages.slice(index + 1)
        if (following.some(row => row.author === "user")) return unknown
        const replies = following.filter(row => !seen.has(row.id) && row.author === "assistant")
        const answer = replies.map(row => row.text).filter(Boolean).join("\n\n")
        if (!answer || replies.some(row => row.busy)) { candidate = ""; continue }
        if (candidate !== answer) { candidate = answer; since = Date.now(); continue }
        if (Date.now() - since >= (muse ? 2500 : 4000)) {
            const messageIDs = muse ? [messages[index], ...replies].map(row => hash(row.id)) : undefined
            return { status: "received", answer, messageIDs }
        }
    }
    return unknown
}

let receipt
try { receipt = await perform() }
catch { receipt = attempted ? unknown : blocked }
console.log("DASHBOARD_RESULT " + Buffer.from(JSON.stringify(receipt)).toString("base64"))
