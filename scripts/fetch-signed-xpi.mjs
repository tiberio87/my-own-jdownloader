// Mozilla signs a version number only once. When a release run fails after signing, the next run cannot sign that version
// again: this downloads the file Mozilla already has. Writes nothing when the version has not been submitted yet.
// Usage: node scripts/fetch-signed-xpi.mjs <add-on id> <version> <out file>   (WEB_EXT_API_KEY / WEB_EXT_API_SECRET)
import { createHash, createHmac, randomUUID } from 'node:crypto'
import { writeFileSync } from 'node:fs'

const [id, version, out] = process.argv.slice(2)
const { WEB_EXT_API_KEY: key, WEB_EXT_API_SECRET: secret } = process.env
if (!id || !version || !out || !key || !secret) throw new Error('usage: fetch-signed-xpi.mjs <add-on id> <version> <out file>, with WEB_EXT_API_KEY and WEB_EXT_API_SECRET set')

const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url')
const authorization = () => {
  const now = Math.floor(Date.now() / 1000)
  const data = `${encode({ alg: 'HS256', typ: 'JWT' })}.${encode({ iss: key, jti: randomUUID(), iat: now, exp: now + 60 })}`
  return { Authorization: `JWT ${data}.${createHmac('sha256', secret).update(data).digest('base64url')}` }
}

const res = await fetch(`https://addons.mozilla.org/api/v5/addons/addon/${encodeURIComponent(id)}/versions/v${version}/`, { headers: authorization() })
if (res.status === 404) {
  console.log(`${version} is not at Mozilla yet`)
} else {
  if (!res.ok) throw new Error(`Looking up ${version} failed: HTTP ${res.status}`)
  const { file } = await res.json()
  if (file.status !== 'public') throw new Error(`${version} is at Mozilla, but not signed yet (status ${file.status}): run this again later`)
  const download = await fetch(file.url, { headers: authorization() })
  if (!download.ok) throw new Error(`Download of the signed file failed: HTTP ${download.status}`)
  const data = Buffer.from(await download.arrayBuffer())
  if (`sha256:${createHash('sha256').update(data).digest('hex')}` !== file.hash) throw new Error('The downloaded file does not match its hash')
  writeFileSync(out, data)
  console.log(`${version} was signed before, downloaded it`)
}
