(function () {
    'use strict';

    const asphalt = [37, 41, 44];
    const ink = [22, 24, 26];
    const paint = [255, 255, 255];
    const selectableKinds = ['button', 'checkbox', 'list', 'submenu'];
    const categories = ['staff', 'anticheat', 'props', 'connect', 'ban', 'garage', 'chat', 'warn', 'kick', 'note', 'security'];
    const tagTones = { CRITICAL: 'danger', HIGH: 'danger', MEDIUM: 'warn' };

    const byId = function (id) { return document.getElementById(id); };
    const menu = byId('menu');
    const panel = byId('panel');
    const rail = byId('rail');
    const back = byId('back');
    const heading = byId('heading');
    const find = byId('find');
    const search = byId('search');
    const count = byId('count');
    const list = byId('list');
    const status = byId('status');
    const rowsBox = byId('rows');
    const note = byId('note');
    const scrim = byId('scrim');
    const form = byId('dialog');
    const fieldsBox = byId('fields');
    const submit = byId('submit');
    const cancel = byId('cancel');
    const toasts = byId('toasts');

    const queries = new Map();
    let isOpen = false;
    let closeKey = '';
    let closeArmed = false;
    let staff = null;
    let rootTitle = '';
    let page = null;
    let entries = [];
    let cursor = null;
    let mark = null;
    let sectionList = [];
    let sectionKey = '';
    let query = '';
    let dialog = null;
    let mouse = null;
    let wheeled = false;
    let selectTimer = 0;
    let stepTimer = 0;
    let stepping = null;

    function post(name, data) {
        if (typeof window.GetParentResourceName !== 'function') return Promise.resolve();
        return fetch('https://' + window.GetParentResourceName() + '/' + name, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data || {}),
        }).catch(function () {});
    }

    function make(tag, className, text) {
        const node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined && text !== null) node.textContent = text;
        return node;
    }

    function icon(name) {
        const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
        use.setAttribute('href', '#icon-' + (byId('icon-' + name) ? name : 'generic'));
        svg.appendChild(use);
        return svg;
    }

    function luminance(colour) {
        const part = colour.map(function (value) {
            const share = value / 255;
            return share <= 0.03928 ? share / 12.92 : Math.pow((share + 0.055) / 1.055, 2.4);
        });
        return 0.2126 * part[0] + 0.7152 * part[1] + 0.0722 * part[2];
    }

    function contrast(a, b) {
        const first = luminance(a);
        const second = luminance(b);
        return (Math.max(first, second) + 0.05) / (Math.min(first, second) + 0.05);
    }

    function mix(from, to, share) {
        return from.map(function (value, index) {
            return Math.round(value + (to[index] - value) * share);
        });
    }

    function towards(colour, target, against, wanted) {
        let share = 0;
        let result = colour;
        while (contrast(result, against) < wanted && share < 1) {
            share += 0.04;
            result = mix(colour, target, share);
        }
        return result;
    }

    function setAccent(accent) {
        const colour = [accent.r, accent.g, accent.b];
        const light = contrast(colour, paint) >= 3;
        const sign = light ? towards(colour, [0, 0, 0], paint, 4.6) : colour;
        const css = function (value) { return 'rgb(' + value.join(',') + ')'; };
        const style = document.documentElement.style;
        style.setProperty('--accent', css(sign));
        style.setProperty('--on-accent', css(light ? paint : ink));
        style.setProperty('--accent-line', css(towards(colour, paint, asphalt, 4.6)));
    }

    function plain(text) {
        return String(text).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/ς/g, 'σ');
    }

    function copyText(text, button) {
        const box = make('textarea', 'clip');
        const focused = document.activeElement;
        box.value = text;
        document.body.appendChild(box);
        box.select();
        const done = document.execCommand('copy');
        box.remove();
        if (focused && focused !== document.body) focused.focus();
        if (!done) {
            toast('Could not copy. Select the text and press Ctrl+C', 'danger');
            return;
        }
        button.classList.add('done');
        setTimeout(function () { button.classList.remove('done'); }, 1200);
        toast('Copied', 'good');
    }

    function toast(text, tone) {
        const kind = ['good', 'danger', 'warn'].includes(tone) ? tone : 'info';
        const same = Array.from(toasts.children).find(function (node) {
            return node.dataset.text === text && node.dataset.tone === kind;
        });
        if (same) same.remove();
        while (toasts.children.length > 3) toasts.firstChild.remove();

        const node = make('div', 'toast ' + kind);
        node.dataset.text = text;
        node.dataset.tone = kind;
        node.appendChild(icon(kind));
        node.appendChild(make('span', '', text));
        toasts.appendChild(node);
        setTimeout(function () { node.remove(); }, Math.min(9000, 3500 + String(text).length * 40));
    }

    function plateNode(value) {
        return make('span', 'plate', value);
    }

    function badgeNode(text, tone) {
        return make('span', 'badge' + (tone ? ' ' + tone : ''), text);
    }

    function pairNode(key, value, plate) {
        const node = make('div', 'pair');
        if (plate) node.appendChild(plateNode(plate));
        node.appendChild(make('span', 'key', key));
        node.appendChild(make('span', 'value', value || 'none'));
        if (value) {
            const button = make('button', /\S{15,}/.test(value) ? 'copy' : 'copy quiet');
            button.type = 'button';
            button.tabIndex = -1;
            button.setAttribute('aria-label', 'Copy');
            button.appendChild(icon('copy'));
            button.dataset.copy = value;
            node.appendChild(button);
        }
        return node;
    }

    function rowNode(row) {
        const node = make('div', 'row ' + row.kind);
        if (row.tone) node.classList.add(row.tone);
        if (!row.enabled) node.classList.add('off');
        if (row.plate) node.appendChild(plateNode(row.plate));

        const section = page.depth === 1 && row.kind === 'submenu' && sectionList.find(function (entry) {
            return entry.id === row.id;
        });
        if (section) node.appendChild(icon(section.icon));

        node.appendChild(make('span', 'label', row.label));
        if (row.badge) node.appendChild(badgeNode(row.badge, row.badgeTone));

        const tail = make('span', 'tail');
        if (row.right) tail.appendChild(make('span', 'extra', row.right));
        if (row.kind === 'checkbox') {
            tail.appendChild(make('span', row.checked ? 'switch on' : 'switch'));
        } else if (row.kind === 'list') {
            const less = make('button', 'step less');
            const more = make('button', 'step more');
            less.type = more.type = 'button';
            less.tabIndex = more.tabIndex = -1;
            less.dataset.step = -1;
            more.dataset.step = 1;
            less.setAttribute('aria-label', 'Previous');
            more.setAttribute('aria-label', 'Next');
            tail.append(less, make('span', 'choice', row.values[row.listIndex - 1]), more);
        } else if (row.kind === 'submenu') {
            tail.appendChild(make('span', 'chevron'));
        }
        if (tail.firstChild) node.appendChild(tail);
        return node;
    }

    function rowEntry(row) {
        let node;
        if (row.kind === 'label') node = make('h3', 'subhead', row.label);
        else if (row.kind === 'text') node = make('p', 'prose', row.label);
        else if (row.kind === 'info') node = pairNode(row.label, row.right, row.plate);
        else node = rowNode(row);

        const entry = {
            id: row.id,
            row: row,
            node: node,
            key: JSON.stringify(row),
            subhead: row.kind === 'label',
            selectable: row.enabled && selectableKinds.includes(row.kind),
            shown: true,
        };
        entry.text = plain([row.label, row.plate, row.badge, row.keywords, row.kind === 'info' ? row.right : ''].join(' '));
        node.entry = entry;
        return entry;
    }

    function lineEntry(node, text) {
        const entry = { id: 0, node: node, selectable: false, shown: true, text: plain(text) };
        node.entry = entry;
        return entry;
    }

    function recordNode(meta, tone, category, text) {
        const node = make('div', meta ? 'record' : 'record inline');
        const head = make('div', 'record-head');
        if (category) head.appendChild(badgeNode(category, tone));
        if (meta) head.appendChild(make('span', 'when', meta));
        if (head.firstChild) node.appendChild(head);
        node.appendChild(make('div', 'record-text', text));
        return node;
    }

    function unpack(value) {
        if (!/^\{".*\}$/.test(value)) return null;
        try {
            return Object.entries(JSON.parse(value));
        } catch (error) {
            return null;
        }
    }

    function lineEntries(lines) {
        const out = [];
        let record = null;

        lines.forEach(function (raw, index) {
            const line = String(raw);
            const next = String(lines[index + 1] || '');
            let match;

            if (record && /^ {8,}\S/.test(line)) {
                line.trim().split(/\s+\|\s+/).forEach(function (part) {
                    record.node.appendChild(make('div', 'record-who', part));
                });
                record.text += ' ' + plain(line);
                return;
            }
            record = null;

            if (!line.trim()) {
                out.push(lineEntry(make('div', 'space'), ''));
            } else if (/^\s*[-=_*~]{4,}\s*$/.test(line)) {
                out.push(lineEntry(make('hr'), ''));
            } else if ((match = line.match(/^\s*\[(\d{4}-\d\d-\d\d[ T]\d\d:\d\d(?::\d\d)?|never)\]\s+(.*)$/))) {
                const parts = match[2].match(/^([a-z][\w-]*)(:?)(\s+)(.+)$/i);
                const known = parts && (parts[2] || parts[3].length > 1 || categories.includes(parts[1]));
                record = lineEntry(recordNode(match[1], '', known ? parts[1] : '', known ? parts[4] : match[2]), line);
                out.push(record);
            } else if ((match = line.match(/^\s*\[([A-Z][A-Z -]{1,20})\]\s+(.+)$/))) {
                out.push(lineEntry(recordNode('', tagTones[match[1]] || '', match[1].toLowerCase(), match[2]), line));
            } else if ((match = line.match(/^\s*(\p{L}[\p{L}\d ()/'-]{0,30}?)\s*:(?:\s+(.*))?$/u))) {
                const value = (match[2] || '').trim();
                const parts = unpack(value);
                if (parts) {
                    out.push(lineEntry(make('h3', 'subhead', match[1]), ''));
                    parts.forEach(function (part) {
                        out.push(lineEntry(pairNode(part[0], String(part[1])), part.join(' ')));
                    });
                } else if (!value && /^ {2}\S/.test(next)) {
                    out.push(lineEntry(make('h3', 'subhead', match[1]), line));
                } else {
                    out.push(lineEntry(pairNode(match[1], value), line));
                }
            } else if ((match = line.match(/^\s*(\w+)\s+(\1:\S+)\s*$/))
                || (match = line.match(/^ {2}(\S+)\s{2,}(\S.*)$/))) {
                out.push(lineEntry(pairNode(match[1], match[2]), line));
            } else {
                out.push(lineEntry(make('p', /^ {2}/.test(line) ? 'prose indent' : 'prose', line.trim()), line));
            }
        });
        return out;
    }

    function drawSections(sections) {
        const key = JSON.stringify(sections);
        sectionList = sections;
        if (key === sectionKey) return;
        sectionKey = key;
        rail.replaceChildren();
        rail.hidden = sections.length === 0;
        sections.forEach(function (section) {
            const button = make('button', section.active ? 'section active' : 'section');
            button.type = 'button';
            button.tabIndex = -1;
            button.dataset.id = section.id;
            if (section.active) button.setAttribute('aria-current', 'page');
            button.appendChild(icon(section.icon));
            button.appendChild(make('span', '', section.label));
            rail.appendChild(button);
        });
    }

    function drawHeading(message) {
        const header = message.header;
        heading.replaceChildren();
        heading.className = header ? 'card' : '';

        if (header) {
            if (header.plate) heading.appendChild(plateNode(header.plate));
            const body = make('div', 'who');
            const title = make('h1', '', header.title);
            if (header.badge) title.appendChild(badgeNode(header.badge, header.badgeTone));
            body.appendChild(title);
            const facts = make('dl');
            header.facts.forEach(function (fact) {
                const pair = make('div');
                pair.append(make('dt', '', fact[0]), make('dd', '', fact[1]));
                facts.appendChild(pair);
            });
            if (facts.firstChild) body.appendChild(facts);
            heading.appendChild(body);
            return;
        }

        heading.appendChild(make('h1', '', message.title));
        if (message.depth === 1 && staff && staff.name) {
            const line = make('p', 'staff');
            line.append(make('span', '', staff.name), badgeNode(staff.rank));
            heading.appendChild(line);
        } else if (message.subtitle) {
            heading.appendChild(make('p', '', message.subtitle));
        }
    }

    function drawStatus() {
        const shown = entries.some(function (entry) { return entry.shown; });
        let kind = '';
        if (!entries.length) kind = page.loading ? 'loading' : 'empty';
        else if (!shown) kind = 'nothing';
        status.hidden = !kind;
        if (status.className === kind && kind !== 'nothing' && kind !== 'empty') return;
        status.className = kind;
        status.replaceChildren();
        if (kind === 'loading') {
            status.append(make('span', 'lane'), make('p', '', 'Loading'));
        } else if (kind === 'empty') {
            status.appendChild(make('p', '', page.empty));
        } else if (kind === 'nothing') {
            status.append(make('p', '', 'Nothing matches "' + search.value.trim() + '"'), make('p', 'soft', 'Esc clears the search'));
        }
    }

    function drawNote() {
        note.replaceChildren();
        if (!cursor) {
            const scrolls = list.scrollHeight > list.clientHeight ? 'Up and down scroll. ' : '';
            note.appendChild(make('p', 'soft', scrolls + (page.depth > 1 ? 'Backspace goes back, Esc closes' : 'Esc closes')));
            return;
        }

        const row = cursor.row;
        const words = make('div');
        words.id = 'words';
        if (row.kind === 'list') words.className = 'short';
        const label = cursor.node.querySelector('.label');
        if (label.scrollWidth > label.clientWidth) words.appendChild(make('p', 'full', row.label));
        if (row.description) words.appendChild(make('p', '', row.description));
        if (words.firstChild) note.appendChild(words);
        if (row.kind === 'list') {
            const options = make('div', 'options');
            row.values.forEach(function (value, index) {
                const option = make('button', index + 1 === row.listIndex ? 'option active' : 'option', value);
                option.type = 'button';
                option.tabIndex = -1;
                option.dataset.index = index + 1;
                options.appendChild(option);
            });
            note.appendChild(options);
            const active = options.children[row.listIndex - 1];
            options.scrollTop = active.offsetTop - (options.clientHeight - active.offsetHeight) / 2;
        }
        if (!note.firstChild) {
            note.appendChild(make('p', 'soft', page.depth > 1
                ? 'Enter picks, Backspace goes back, Esc closes'
                : 'Enter opens, Tab switches section, Esc closes'));
        }
    }

    function pickable() {
        return entries.filter(function (entry) { return entry.selectable && entry.shown; });
    }

    function reveal(entry, centre) {
        const rows = pickable();
        const node = entry.node;
        const top = node.offsetTop;
        const bottom = top + node.offsetHeight;
        if (entry === rows[0] && bottom <= list.clientHeight) list.scrollTop = 0;
        else if (entry === rows[rows.length - 1] && !centre) list.scrollTop = list.scrollHeight;
        else if (centre) list.scrollTop = (top + bottom - list.clientHeight) / 2;
        else if (top < list.scrollTop) list.scrollTop = top;
        else if (bottom > list.scrollTop + list.clientHeight) list.scrollTop = bottom - list.clientHeight;
    }

    function inView(entry) {
        const middle = entry.node.offsetTop + entry.node.offsetHeight / 2;
        return middle > list.scrollTop && middle < list.scrollTop + list.clientHeight;
    }

    function setCursor(entry, tell) {
        if (cursor) cursor.node.classList.remove('current');
        cursor = entry;
        if (entry) {
            entry.node.classList.add('current');
            const changed = !mark || mark.id !== entry.id;
            mark = { id: entry.id, index: entries.indexOf(entry), row: entry.row };
            if (tell && changed) {
                const target = { page: page.id, id: entry.id };
                clearTimeout(selectTimer);
                selectTimer = setTimeout(function () { post('menuSelect', target); }, 80);
            }
        }
        drawNote();
    }

    function move(amount, wrap) {
        const rows = pickable();
        if (!rows.length) {
            list.scrollTop += Math.sign(amount) * (Math.abs(amount) > 1 ? list.clientHeight * 0.9 : list.clientHeight * 0.12);
            return;
        }
        let index = rows.indexOf(cursor) + amount;
        if (wrap) index = (index + rows.length) % rows.length;
        index = Math.max(0, Math.min(rows.length - 1, index));
        setCursor(rows[index], true);
        reveal(rows[index]);
    }

    function pageSize() {
        const height = cursor ? cursor.node.offsetHeight : 1;
        return Math.max(1, Math.floor(list.clientHeight / height) - 1);
    }

    function filter() {
        const words = query.split(/\s+/).filter(Boolean);
        let matches = 0;
        entries.forEach(function (entry) {
            const shown = !words.length || (!entry.subhead && entry.text !== ''
                && words.every(function (word) { return entry.text.includes(word); }));
            if (shown) matches += 1;
            if (shown !== entry.shown) {
                entry.shown = shown;
                entry.node.hidden = !shown;
            }
        });
        count.textContent = words.length ? matches + ' found' : '';
        find.classList.toggle('used', search.value !== '');
        drawStatus();
    }

    function applySearch() {
        const wanted = plain(search.value).trim();
        if (wanted === query) {
            find.classList.toggle('used', search.value !== '' || document.activeElement === search);
            return;
        }
        if (!query) list.style.minHeight = list.offsetHeight + 'px';
        query = wanted;
        filter();
        if (!query) list.style.minHeight = '';

        const rows = pickable();
        let best = rows[0] || null;
        if (query) {
            best = rows.find(function (entry) { return entry.row.plate && plain(entry.row.plate) === query; }) || best;
        } else if (cursor && cursor.shown) {
            best = cursor;
        }
        setCursor(best, true);
        if (best) reveal(best, true);
        else list.scrollTop = 0;
    }

    function clearSearch() {
        search.value = '';
        applySearch();
        search.blur();
        find.classList.remove('used');
    }

    function render(message) {
        const same = page && page.id === message.page;
        const lines = message.lines || [];
        const height = list.offsetHeight;
        wheeled = false;
        const scroll = same && page.scroll !== undefined ? page.scroll : list.scrollTop;

        if (!same) {
            if (page) queries.set(page.id, search.value);
            search.value = message.keepSearch && queries.get(message.page) || '';
            query = plain(search.value).trim();
            mark = null;
            search.blur();
            clearTimeout(selectTimer);
        }

        page = {
            id: message.page,
            depth: message.depth,
            title: message.title,
            loading: message.loading,
            empty: message.empty,
            canRefresh: message.canRefresh,
            lines: lines,
        };
        if (message.depth === 1) rootTitle = message.title;

        drawSections(message.sections);
        drawHeading(message);
        back.hidden = message.depth < 2;
        byId('brand').hidden = message.depth > 1 || !menu.classList.contains('branded');
        byId('back-label').textContent = message.path[message.path.length - 2] || rootTitle || 'Back';
        byId('copy').hidden = !lines.length;
        byId('refresh').hidden = !message.canRefresh;
        byId('refresh').classList.toggle('busy', message.loading);
        byId('seek').hidden = Boolean(message.searchable);
        find.classList.toggle('pinned', Boolean(message.searchable));
        search.placeholder = message.searchable || 'Search this page';
        list.style.setProperty('--rows', message.maxRows || 10);
        list.classList.toggle('report', lines.length > 0);

        const known = new Map();
        if (same) entries.forEach(function (entry) { if (entry.id) known.set(entry.id, entry); });
        entries = message.items.map(function (row) {
            const old = known.get(row.id);
            if (stepping && stepping.id === row.id) row.listIndex = stepping.row.listIndex;
            return old && old.key === JSON.stringify(row) ? old : rowEntry(row);
        }).concat(lineEntries(lines));

        const longest = entries.reduce(function (most, entry) {
            const plate = entry.row && entry.row.plate;
            return plate ? Math.max(most, Math.min(10, plate.length)) : most;
        }, 2);
        list.style.setProperty('--plate', longest);

        const box = rowsBox.children;
        const unchanged = box.length === entries.length && entries.every(function (entry, index) {
            return box[index] === entry.node;
        });
        if (!unchanged) {
            const fragment = document.createDocumentFragment();
            entries.forEach(function (entry) { fragment.appendChild(entry.node); });
            rowsBox.replaceChildren(fragment);
        }

        if (!same) list.style.minHeight = query && entries.length ? list.offsetHeight + 'px' : '';
        else if (!query) list.style.minHeight = !entries.length && message.loading ? height + 'px' : '';
        filter();

        if (!entries.length) {
            page.scroll = same ? scroll : 0;
            setCursor(null);
            return;
        }

        const rows = pickable();
        const pick = function (id) {
            return id && rows.find(function (entry) { return entry.id === id; });
        };
        const previous = mark;
        let target = previous && (pick(previous.id) || rows.find(function (entry) {
            return ['kind', 'label', 'plate'].every(function (name) { return entry.row[name] === previous.row[name]; });
        })) || pick(message.selected);
        if (!target && previous) {
            target = rows.filter(function (entry) { return entries.indexOf(entry) <= previous.index; }).pop();
        }
        target = target || rows[0] || null;
        setCursor(target, Boolean(previous) && target && target.id !== message.selected);

        if (previous || same) list.scrollTop = scroll;
        if (target && !previous) reveal(target, true);
        else if (target && previous.id !== target.id) reveal(target);
        else if (!same) list.scrollTop = 0;
    }

    function patch(message) {
        if (!page || page.id !== message.page) return;
        const index = entries.findIndex(function (entry) { return entry.id === message.item.id; });
        if (index < 0) return;
        const old = entries[index];
        if (stepping && stepping.id === old.id) message.item.listIndex = stepping.row.listIndex;
        const entry = rowEntry(message.item);
        entry.shown = old.shown;
        entry.node.hidden = !old.shown;
        entries[index] = entry;
        old.node.replaceWith(entry.node);
        if (cursor === old) {
            cursor = null;
            setCursor(entry.selectable ? entry : null);
        }
    }

    function flushStep() {
        if (!stepping) return Promise.resolve();
        const data = { page: page.id, id: stepping.id, index: stepping.row.listIndex };
        clearTimeout(stepTimer);
        stepping = null;
        return post('menuList', data);
    }

    function setStep(entry, index) {
        if (stepping && stepping !== entry) flushStep();
        entry.row.listIndex = index;
        entry.key = '';
        entry.node.querySelector('.choice').textContent = entry.row.values[index - 1];
        stepping = entry;
        clearTimeout(stepTimer);
        stepTimer = setTimeout(flushStep, 70);
        drawNote();
    }

    function step(entry, amount) {
        const total = entry.row.values.length;
        setStep(entry, (entry.row.listIndex - 1 + amount + total) % total + 1);
    }

    function activate(entry) {
        const data = { page: page.id, id: entry.id };
        clearTimeout(selectTimer);
        flushStep().then(function () { post('menuActivate', data); });
    }

    function goBack() {
        flushStep();
        post('menuBack');
    }

    function goSection(amount) {
        if (!sectionList.length) return;
        const active = sectionList.findIndex(function (section) { return section.active; });
        let index = active + amount;
        if (active < 0) index = amount > 0 ? 0 : sectionList.length - 1;
        openSection(sectionList[(index + sectionList.length) % sectionList.length].id);
    }

    function openSection(id) {
        flushStep();
        drawSections(sectionList.map(function (section) {
            return Object.assign({}, section, { active: section.id === id });
        }));
        post('menuSection', { id: id });
    }

    function refresh() {
        if (page && page.canRefresh) post('menuRefresh', { page: page.id });
    }

    function openMenu(message) {
        if (message.accent) setAccent(message.accent);
        const side = ['left', 'center'].includes(message.position) ? message.position : 'right';
        menu.className = side + (message.brand ? ' branded' : '');
        toasts.className = side + ' beside';
        closeKey = String(message.key || '').toLowerCase();
        closeArmed = false;
        staff = message.staff || null;
        page = null;
        mouse = null;
        wheeled = false;
        queries.clear();
        isOpen = true;
        menu.hidden = true;
    }

    function closeMenu() {
        isOpen = false;
        menu.hidden = true;
        toasts.classList.remove('beside');
        clearTimeout(selectTimer);
        clearTimeout(stepTimer);
        stepping = null;
        page = null;
        entries = [];
        cursor = null;
        mark = null;
        query = '';
        search.value = '';
        search.blur();
        rowsBox.replaceChildren();
    }

    function markChips(chips, value) {
        Array.from(chips.children).forEach(function (chip) {
            chip.classList.toggle('active', chip.dataset.value === value);
        });
    }

    function valueField(field, box, name) {
        const long = field.type === 'text' && field.max > 80;
        const input = make(long ? 'textarea' : 'input');
        const presets = field.presets || [];
        const chips = make('div', 'chips');
        const total = make('span', 'total');
        const isNumber = field.type === 'number';
        if (long) input.rows = 2;
        else input.type = 'text';
        if (isNumber) input.inputMode = 'numeric';
        if (field.max) input.maxLength = field.max;
        input.placeholder = field.placeholder || '';
        input.autocomplete = 'off';
        input.spellcheck = false;
        input.value = field.default === undefined || field.default === null ? '' : String(field.default);
        if (field.max > 20) box.querySelector('.field-top').appendChild(total);
        box.appendChild(input);

        const changed = function () {
            total.textContent = Array.from(input.value).length + ' of ' + field.max;
            markChips(chips, input.value.trim());
        };
        const fill = function (value) {
            input.value = String(value);
            input.dispatchEvent(new Event('input'));
        };

        if (presets.length) {
            presets.forEach(function (preset) {
                const chip = make('button', 'chip', preset.label);
                chip.type = 'button';
                chip.tabIndex = -1;
                chip.dataset.value = String(preset.value);
                chip.addEventListener('click', function () {
                    fill(preset.value);
                    input.focus();
                });
                chips.appendChild(chip);
            });
            box.appendChild(chips);
            input.addEventListener('keydown', function (event) {
                if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
                event.preventDefault();
                const amount = event.key === 'ArrowDown' ? 1 : -1;
                const at = presets.findIndex(function (preset) { return String(preset.value) === input.value.trim(); });
                const index = at < 0 ? (amount > 0 ? 0 : presets.length - 1) : (at + amount + presets.length) % presets.length;
                fill(presets[index].value);
            });
        }
        input.addEventListener('input', changed);
        changed();

        return {
            focusable: input,
            focus: function () {
                input.focus();
                input.select();
            },
            read: function () {
                const text = input.value.replace(/\s*\n\s*/g, ' ').trim();
                return isNumber && text !== '' ? Number(text) : text;
            },
            problem: function () {
                const text = input.value.trim();
                if (!text) return field.required ? (isNumber ? 'Enter a number' : 'Fill in the ' + name.toLowerCase()) : '';
                if (!isNumber) return '';
                if (!/^-?\d+(\.\d+)?$/.test(text)) return 'That is not a number';
                if (field.whole && text.includes('.')) return 'Whole numbers only';
                if (typeof field.min === 'number' && Number(text) < field.min) return 'The lowest is ' + field.min;
                if (typeof field.maxValue === 'number' && Number(text) > field.maxValue) return 'The highest is ' + field.maxValue;
                return '';
            },
        };
    }

    function choiceField(field, box, name) {
        const letters = field.choices.reduce(function (sum, choice) { return sum + String(choice.label).length + 3; }, 0);
        const flat = field.choices.length <= 5 && letters <= 44;
        const group = make('div', flat ? 'segments' : 'choices');
        let chosen = Number(field.default) || 0;
        if (!field.choices[chosen - 1]) chosen = field.required ? 0 : 1;
        group.tabIndex = 0;
        group.setAttribute('role', 'radiogroup');
        group.setAttribute('aria-label', name);

        const draw = function () {
            Array.from(group.children).forEach(function (node, index) {
                node.classList.toggle('active', index + 1 === chosen);
                node.setAttribute('aria-checked', String(index + 1 === chosen));
            });
            const active = group.children[chosen - 1];
            if (!active || flat) return;
            if (active.offsetTop < group.scrollTop) group.scrollTop = active.offsetTop;
            const over = active.offsetTop + active.offsetHeight - group.clientHeight;
            if (over > group.scrollTop) group.scrollTop = over;
        };
        const choose = function (index) {
            chosen = index;
            draw();
            group.dispatchEvent(new Event('input'));
        };

        field.choices.forEach(function (choice, index) {
            const option = make('div', 'pick', choice.label);
            option.setAttribute('role', 'radio');
            option.addEventListener('click', function () {
                choose(index + 1);
                group.focus();
            });
            group.appendChild(option);
        });
        group.addEventListener('keydown', function (event) {
            const amount = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[event.key];
            if (!amount) return;
            event.preventDefault();
            const size = field.choices.length;
            choose(chosen ? (chosen - 1 + amount + size) % size + 1 : (amount > 0 ? 1 : size));
        });
        box.appendChild(group);
        draw();

        return {
            focusable: group,
            focus: function () { group.focus(); draw(); },
            read: function () { return chosen; },
            problem: function () { return chosen ? '' : 'Pick one'; },
        };
    }

    function openDialog(message) {
        const fields = message.fields || [];
        search.blur();
        byId('dialog-title').textContent = message.title;
        byId('dialog-text').textContent = message.text || '';
        byId('dialog-text').hidden = !message.text;
        submit.textContent = message.submit || 'OK';
        submit.disabled = cancel.disabled = false;
        form.className = message.tone || '';
        fieldsBox.replaceChildren();
        scrim.hidden = false;

        dialog = { token: message.token, tried: false, fields: [], openedAt: performance.now() };
        fields.forEach(function (field) {
            const name = field.label || message.title;
            const box = make('div', 'field');
            const top = make('div', 'field-top');
            const help = make('p', 'help', field.hint || '');
            if (field.label) top.appendChild(make('span', 'name', field.label));
            box.appendChild(top);
            const control = field.type === 'choice' ? choiceField(field, box, name) : valueField(field, box, name);
            control.focusable.setAttribute('aria-label', name);
            box.appendChild(help);
            fieldsBox.appendChild(box);

            control.id = field.id;
            control.check = function () {
                const problem = control.problem();
                box.classList.toggle('wrong', problem !== '');
                help.textContent = problem || field.hint || '';
                return problem === '';
            };
            control.focusable.addEventListener('input', function () {
                if (dialog.tried) control.check();
            });
            dialog.fields.push(control);
        });

        if (dialog.fields.length) dialog.fields[0].focus();
        else submit.focus();
    }

    function hideDialog() {
        dialog = null;
        scrim.hidden = true;
        if (document.activeElement) document.activeElement.blur();
        fieldsBox.replaceChildren();
        mouse = null;
    }

    function submitDialog() {
        if (!dialog) return;
        dialog.tried = true;
        const wrong = dialog.fields.filter(function (control) { return !control.check(); });
        if (wrong.length) {
            wrong[0].focus();
            return;
        }
        const values = {};
        dialog.fields.forEach(function (control) { values[control.id] = control.read(); });
        const token = dialog.token;
        hideDialog();
        post('dialogSubmit', { token: token, values: values });
    }

    function cancelDialog() {
        if (!dialog) return;
        const token = dialog.token;
        hideDialog();
        post('dialogCancel', { token: token });
    }

    function dialogKey(event) {
        if (event.key === 'Escape') {
            event.preventDefault();
            if (!event.repeat) cancelDialog();
        } else if (event.key === 'Enter') {
            event.preventDefault();
            if (event.repeat || event.isComposing || performance.now() - dialog.openedAt < 300) return;
            if (document.activeElement === cancel) cancelDialog();
            else submitDialog();
        } else if (event.key === 'Tab') {
            event.preventDefault();
            const stops = dialog.fields.map(function (control) { return control.focusable; }).concat(submit, cancel);
            const at = stops.indexOf(document.activeElement);
            const index = at < 0 ? 0 : (at + (event.shiftKey ? -1 : 1) + stops.length) % stops.length;
            if (dialog.fields[index]) dialog.fields[index].focus();
            else stops[index].focus();
        } else if (event.key === 'F5') {
            event.preventDefault();
        }
    }

    function menuKey(event) {
        const key = event.key;
        const typing = document.activeElement === search;

        if (closeKey && key.toLowerCase() === closeKey) {
            event.preventDefault();
            if (!event.repeat) closeArmed = true;
            return;
        }
        if (event.ctrlKey || event.altKey || event.metaKey) {
            if (event.altKey && event.ctrlKey && key.length === 1) search.focus();
            return;
        }
        wheeled = false;

        const actions = {
            ArrowUp: function () { move(-1, !event.repeat); },
            ArrowDown: function () { move(1, !event.repeat); },
            PageUp: function () { move(-Math.max(2, pageSize())); },
            PageDown: function () { move(Math.max(2, pageSize())); },
            Home: function () { if (cursor) move(-entries.length); else list.scrollTop = 0; },
            End: function () { if (cursor) move(entries.length); else list.scrollTop = list.scrollHeight; },
            Enter: function () {
                if (event.repeat || !cursor) return;
                if (inView(cursor)) activate(cursor);
                else reveal(cursor, true);
            },
            Tab: function () { if (!event.repeat) goSection(event.shiftKey ? -1 : 1); },
            F5: function () { if (!event.repeat) refresh(); },
            Escape: function () {
                if (event.repeat) return;
                if (search.value) clearSearch();
                else post('menuClose');
            },
        };

        if (actions[key]) {
            event.preventDefault();
            actions[key]();
        } else if (key === 'ArrowLeft' || key === 'ArrowRight') {
            if (!cursor || cursor.row.kind !== 'list') return;
            event.preventDefault();
            step(cursor, key === 'ArrowLeft' ? -1 : 1);
        } else if (key === 'Backspace') {
            if (search.value) {
                search.focus();
                return;
            }
            event.preventDefault();
            if (!event.repeat) goBack();
        } else if (key === '/' && !search.value) {
            event.preventDefault();
            startSearch();
        } else if (key === ' ' && !search.value) {
            event.preventDefault();
        } else if (!typing && (key.length === 1 || key === 'Dead' || key === 'Process')) {
            startSearch();
        }
    }

    function point(target) {
        const node = target && target.closest && target.closest('#rows > *');
        if (node && node.entry.selectable && node.entry !== cursor) setCursor(node.entry, true);
    }

    function startSearch() {
        search.focus();
        find.classList.add('used');
    }

    document.addEventListener('keydown', function (event) {
        if (dialog) dialogKey(event);
        else if (isOpen && page) menuKey(event);
    });

    document.addEventListener('keyup', function (event) {
        if (!closeKey || event.key.toLowerCase() !== closeKey || !closeArmed) return;
        closeArmed = false;
        if (isOpen && !dialog) post('menuClose');
    });

    document.addEventListener('mousemove', function (event) {
        const still = !mouse || (mouse.x === event.clientX && mouse.y === event.clientY);
        mouse = { x: event.clientX, y: event.clientY };
        if (!still && !dialog) point(event.target);
    });

    list.addEventListener('wheel', function () { wheeled = true; }, { passive: true });
    list.addEventListener('scroll', function () {
        if (wheeled && mouse) point(document.elementFromPoint(mouse.x, mouse.y));
    });

    rowsBox.addEventListener('click', function (event) {
        const copy = event.target.closest('.copy');
        if (copy) {
            copyText(copy.dataset.copy, copy);
            return;
        }
        const node = event.target.closest('#rows > *');
        if (!node || !node.entry.selectable) return;
        if (node.entry !== cursor) setCursor(node.entry, true);
        const button = event.target.closest('.step');
        if (button) step(node.entry, Number(button.dataset.step));
        else activate(node.entry);
    });

    note.addEventListener('click', function (event) {
        const option = event.target.closest('.option');
        if (option) setStep(cursor, Number(option.dataset.index));
    });

    rail.addEventListener('click', function (event) {
        const button = event.target.closest('.section');
        if (button) openSection(Number(button.dataset.id) || button.dataset.id);
    });

    document.addEventListener('mousedown', function (event) {
        if (event.target.closest('button, .pick, .row')) event.preventDefault();
        else if (dialog && !event.target.closest('input, textarea')) event.preventDefault();
    });

    back.addEventListener('click', goBack);
    byId('refresh').addEventListener('click', refresh);
    byId('seek').addEventListener('click', startSearch);
    byId('close').addEventListener('click', function () { post('menuClose'); });
    byId('copy').addEventListener('click', function () {
        copyText([page.title].concat(page.lines).join('\n'), byId('copy'));
    });
    search.addEventListener('input', applySearch);
    search.addEventListener('blur', function () { find.classList.toggle('used', search.value !== ''); });
    form.addEventListener('submit', function (event) { event.preventDefault(); });
    submit.addEventListener('click', submitDialog);
    cancel.addEventListener('click', cancelDialog);

    const handlers = {
        'menu:open': openMenu,
        'menu:close': closeMenu,
        'menu:render': function (message) {
            if (!isOpen) return;
            menu.hidden = false;
            render(message);
        },
        'menu:patch': patch,
        'menu:toast': function (message) { toast(message.text, message.tone); },
        'dialog:open': openDialog,
        'dialog:close': function (message) {
            if (dialog && dialog.token === message.token) hideDialog();
        },
    };

    window.addEventListener('message', function (event) {
        const handler = event.data && handlers[event.data.action];
        if (handler) handler(event.data);
    });
})();
