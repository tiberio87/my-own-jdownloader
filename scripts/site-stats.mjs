// Puts the GitHub numbers into the landing page (run by the Pages workflow): stars, image pulls, client downloads.
// Also writes badges/pulls.json and badges/downloads.json (shields.io endpoint format) for the badges in the README.
// A number that cannot be read is left out; the page is deployed either way.
import { mkdir, readFile, writeFile } from 'node:fs/promises'

const repo = process.env.GITHUB_REPOSITORY || 'bennyborn/my-own-jdownloader'
const token = process.env.GITHUB_TOKEN
const page = new URL('../site/index.html', import.meta.url)

async function get(url, headers = {}) {
  const res = await fetch(url, { headers, signal: AbortSignal.timeout(20_000) })
  if (!res.ok) throw new Error(`${res.status} ${url}`)
  return res
}
const api = async (path) =>
  (await get(`https://api.github.com/repos/${repo}${path}`, token ? { authorization: `Bearer ${token}` } : {})).json()

async function stars() {
  return (await api('')).stargazers_count
}

// Only what people install: release.json and the update manifest are polled by the clients and would inflate the sum.
async function downloads() {
  let sum = 0
  for (let n = 1; ; n++) {
    const releases = await api(`/releases?per_page=100&page=${n}`)
    for (const release of releases)
      for (const asset of release.assets) if (/\.(apk|xpi|zip)$/.test(asset.name)) sum += asset.download_count
    if (releases.length < 100) return sum
  }
}

// GitHub has no API for the pulls of a public image: read them from the package page.
async function pulls() {
  const html = await (await get(`https://github.com/${repo}/pkgs/container/${repo.split('/')[1]}`)).text()
  const match = html.match(/Total downloads<\/span>\s*<h3 title="(\d+)"/)
  if (!match) throw new Error('pull count not found on the package page')
  return Number(match[1])
}

const items = [
  [stars, 'GitHub stars', 'star'],
  [pulls, 'image pulls', 'box', { file: 'pulls', label: 'image pulls' }],
  [downloads, 'downloads', 'download', { file: 'downloads', label: 'client downloads' }],
]
const badges = new URL('../site/badges/', import.meta.url)
const short = new Intl.NumberFormat('en-US', { notation: 'compact', maximumFractionDigits: 1 })
await mkdir(badges, { recursive: true })
const parts = []
for (const [read, label, icon, badge] of items) {
  try {
    const value = await read()
    if (value > 0) parts.push(`<span><b><svg class="i" aria-hidden="true"><use href="#i-${icon}" /></svg>${value.toLocaleString('en-US')}</b> ${label}</span>`)
    if (value > 0 && badge) {
      const json = { schemaVersion: 1, label: badge.label, message: short.format(value), color: '10ac84' }
      await writeFile(new URL(`${badge.file}.json`, badges), JSON.stringify(json))
    }
  } catch (error) {
    console.log(`::warning::${label}: ${error.message}`)
  }
}

const html = await readFile(page, 'utf8')
if (!html.includes('__STATS__')) throw new Error('__STATS__ is missing in site/index.html')
await writeFile(page, html.replace('__STATS__', parts.join('')))
console.log(parts.join(' ').replace(/<[^>]+>/g, ''))
