'use strict';

const navigation = document.querySelector('#navigation');
const summary = document.querySelector('#summary');
const frame = document.querySelector('#report');
const title = document.querySelector('#report-title');
const openReport = document.querySelector('#open-report');
const welcome = document.querySelector('#welcome');
const error = document.querySelector('#error');
const statusNames = { passed: 'Réussi', failed: 'Échec', running: 'En cours', 'not-run': 'Non exécuté' };
const freshnessNames = {
  fresh: 'Mis à jour pendant l’audit',
  stale: 'Antérieur à l’audit',
  changed: 'Modifié depuis l’audit',
  unknown: 'Ancienneté inconnue',
};
let selected = '';
let opened = new Set();
let firstRender = true;
let lastData = '';

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

function selectReport(module, group, file, button) {
  selected = new URL(file.url).pathname;
  navigation.querySelectorAll('.selected').forEach((item) => item.classList.remove('selected'));
  button.classList.add('selected');
  title.textContent = `${module} / ${group} / ${file.name}`;
  frame.src = file.url;
  frame.hidden = false;
  welcome.hidden = true;
  openReport.href = file.url;
  openReport.hidden = false;
}

function render(data) {
  if (!firstRender) opened = new Set([...navigation.querySelectorAll('details[open]')].map((item) => item.dataset.module));
  navigation.replaceChildren();
  const counts = { passed: 0, failed: 0, running: 0, 'not-run': 0 };
  for (const module of data.modules) {
    counts[module.status] = (counts[module.status] || 0) + 1;
    const details = element('details');
    details.dataset.module = module.name;
    details.open = firstRender || opened.has(module.name);
    const heading = element('summary', '', module.name);
    heading.append(element('span', `badge ${module.status}`, statusNames[module.status] || module.status));
    details.append(heading);
    if (!module.groups.length) details.append(element('div', 'missing', 'Aucun rapport déclaré'));
    for (const group of module.groups) {
      const container = element('div', 'group');
      container.append(element('div', 'group-title', group.label));
      if (!group.files.length) container.append(element('div', group.error ? 'error' : 'missing', group.error || 'Rapport indisponible'));
      for (const file of group.files) {
        const isSelected = selected === new URL(file.url).pathname;
        if (isSelected && frame.src !== file.url) {
          frame.src = file.url;
          openReport.href = file.url;
        }
        const button = element('button', `report-link${isSelected ? ' selected' : ''}`, file.name);
        button.type = 'button';
        button.append(element('span', 'freshness', freshnessNames[file.freshness] || file.freshness));
        button.addEventListener('click', () => selectReport(module.name, group.label, file, button));
        container.append(button);
      }
      details.append(container);
    }
    navigation.append(details);
  }
  summary.textContent = `${counts.passed} réussis · ${counts.failed} en échec · ${counts.running} en cours · ${counts['not-run']} non exécutés`;
  if (data.started) {
    const operation = data.lastModule ? `Mise à jour : ${data.lastModule}` : 'Audit';
    summary.textContent += ` | ${operation} · ${new Date(data.started).toLocaleString()}`;
  }
  firstRender = false;
}

async function refresh() {
  try {
    const response = await fetch('/api/audit', { cache: 'no-store' });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    const serialized = JSON.stringify(data);
    if (serialized !== lastData) {
      render(data);
      lastData = serialized;
    }
    error.hidden = true;
  } catch (reason) {
    error.textContent = `Impossible de charger l’audit : ${reason.message}. Vérifiez le serveur local.`;
    error.hidden = false;
  }
}

refresh();
setInterval(refresh, 10000);
