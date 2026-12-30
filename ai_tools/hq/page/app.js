// The panel: what the managers' agents are doing. The part after # says which manager, project/name.
'use strict';

const EVERY = 5000;
const $ = id => document.getElementById(id);

// Puts text into HTML safely. Everything shown comes through here
const escape = text => String(text ?? '').replace(/[&<>"']/g, sign => `&#${sign.charCodeAt(0)};`);
const html = (parts, ...values) => ({
    html: parts.reduce((all, part, at) => {
        const value = values[at - 1];
        return all + (Array.isArray(value) ? value.map(one => one.html).join('') : value?.html ?? escape(value)) + part;
    }),
});

const wanted = () => decodeURIComponent(location.hash.slice(1));
// Questions come in Markdown
const plain = text => text.replace(/`/g, '');
const count = (number, what) => `${number} ${what}${number === 1 ? '' : 's'}`;
const since = minutes => minutes < 1 ? 'just now' : minutes < 90 ? `${minutes} min` : `${Math.round(minutes / 60)} hours`;

function piece(ticket) {
    const stopped = ticket.state === 'stopped';
    const mark = stopped || ticket.doing.includes('your yes') ? html`<span class="mark amber">?</span>`
        : ticket.minutes === null ? html`<span class="mark quiet">○</span>` : html`<span class="mark blue">●</span>`;
    const inside = html`${mark}<span><i>#${ticket.id}</i> ${ticket.title}</span><span>${ticket.doing}${ticket.minutes === null ? '' : `, ${since(ticket.minutes)}`}</span>`;
    return ticket.link ? html`<a class="piece" href="${ticket.link}" target="_blank" rel="noreferrer">${inside}</a>`
        : html`<div class="piece">${inside}</div>`;
}

function task(one) {
    const done = one.tickets.filter(ticket => ticket.state === 'done');
    const open = one.tickets.filter(ticket => ticket.state !== 'done');
    const slip = one.slip ? html`<p class="quiet">${one.slip}</p>` : '';
    const closed = done.length ? html`<details data-key="${one.title}"><summary>${done.length} ${open.length ? 'more ' : ''}done</summary>${done.map(ticket =>
        html`<a class="piece" href="${ticket.link}" target="_blank" rel="noreferrer"><span class="mark green">✓</span><span><i>#${ticket.id}</i> ${ticket.title}</span><span></span></a>`)}</details>` : '';
    return html`<section class="task"><div class="head"><h2>${one.title}</h2><span>${one.left}</span></div>${slip}${open.map(piece)}${closed}</section>`;
}

function manager(shown) {
    const needs = shown.needs.map(one => html`<div class="needs"><p>${plain(one.text)}</p><p class="quiet"><span class="amber">Needs you</span> for ${since(one.minutes)}. Answer in the chat</p></div>`);
    const gone = shown.gone ? html`<div class="needs"><p>This manager's thread is archived or deleted</p><p class="quiet">Nothing new starts or merges. Type /manager ${shown.name} in a thread to go on</p></div>` : '';
    const repair = shown.repair ? html`<p class="quiet amber">${shown.repair}</p>` : '';
    const tasks = shown.tasks.length ? shown.tasks.map(task) : html`<p class="quiet">Nothing is open. Ask the manager for something in the chat.</p>`;
    const done = shown.done.length ? html`<section class="task"><details data-key="today"><summary>${shown.done.length} done today</summary>${shown.done.map(one =>
        html`<div class="piece"><span class="mark green">✓</span><span>${one.title}</span><span>${one.at}</span></div>`)}</details></section>` : '';
    return html`${gone}${needs}${repair}${tasks}${done}`;
}

function everyone(projects) {
    const names = Object.keys(projects);
    if (!names.length) {
        return html`<p class="quiet">There are no managers yet. Type /manager and a name, such as /manager camera, in a T3 Code thread.</p>`;
    }
    return html`${names.map(name => html`<p class="group">${name}</p>${projects[name].map(one => html`<a class="row" href="#${encodeURIComponent(one.key)}"><b>${one.name}</b>${
        one.gone ? html`<span class="amber">its thread is gone</span>` : one.needs ? html`<span class="amber">${plain(one.needs)}</span>`
            : html`<span class="quiet">${one.tasks ? `${count(one.tasks, 'request')}, ${one.running} running` : 'nothing open'}</span>`}<span class="quiet">${one.needs ? 'waits for you' : one.left}</span></a>`)}`)}`;
}

let before = '';

function show(found) {
    const shown = found.manager;
    const page = shown ? manager(shown) : everyone(found.projects);
    const key = wanted();
    const tabs = shown || key ? html`${shown ? html`<a href="#${encodeURIComponent(key)}" aria-current="page">${shown.name}</a>` : ''}<a href="#" ${shown ? '' : html`aria-current="page"`}>All managers</a>` : html`<a href="#" aria-current="page">All managers</a>`;
    const text = tabs.html + page.html;
    if (text !== before) {
        const open = new Set([...document.querySelectorAll('details[open]')].map(one => one.dataset.key));
        $('tabs').innerHTML = tabs.html;
        $('page').innerHTML = page.html;
        document.querySelectorAll('details').forEach(one => { one.open = open.has(one.dataset.key); });
        before = text;
    }
    document.title = shown ? `Manager: ${shown.name}` : 'Managers';
    const checked = found.problem ? html`<span class="amber">hq has trouble: ${found.problem}</span>`
        : html`<span>${found.checked === null ? 'Not checked yet' : `Checked ${found.checked < 1 ? 'just now' : `${since(found.checked)} ago`}, all fine`}</span>`;
    $('foot').innerHTML = checked.html;
}

async function look() {
    try {
        const answer = await fetch(`api/panel?manager=${encodeURIComponent(wanted())}`, { cache: 'no-store' });
        if (!answer.ok) throw new Error(answer.statusText);
        show(await answer.json());
    } catch {
        $('foot').innerHTML = html`<span class="amber">hq doesn't answer. What is shown may be old</span>`.html;
    }
}

addEventListener('hashchange', look);
document.addEventListener('visibilitychange', () => document.hidden || look());
setInterval(() => document.hidden || look(), EVERY);
look();
