import { ref, type Component } from 'vue'
import { Bell, Cog, Lock, ShieldCheck, CreditCard, Download, KeyRound, Globe, Link2, Network, Plug, Puzzle, RefreshCw, SquareMenu, LockKeyhole, Info, Blocks, PackagePlus } from '@lucide/vue'
import { appHas, inApp, type AppFeature } from './appBridge'
import { parseHash } from './devices'

// The sections of the settings page (the sidebar). `scope` says where the settings of a section live:
// "jd" on the JDownloader of the shown device (its own config, shared with every other client), "ui" only in
// this web interface, "app" on the phone (the Android and the iOS app only). The page shows that clearly. New settings get a new entry here and a component.
export type SettingsScope = 'jd' | 'ui' | 'app'
export interface SettingsSection {
  id: string
  label: string
  icon: Component
  scope: SettingsScope
  // Scope "jd": the category of backend/src/jdconfig.ts
  category?: string
  // Scope "app": only shown if the app can do this (the iOS app can do less than the Android app)
  feature?: AppFeature
}
const ALL_SECTIONS: SettingsSection[] = [
  { id: 'app-connection', label: 'Connection', icon: Network, scope: 'app' },
  { id: 'app-notifications', label: 'Notifications', icon: Bell, scope: 'app', feature: 'notify' },
  { id: 'app-captchas', label: 'Captchas', icon: ShieldCheck, scope: 'app', feature: 'solve' },
  { id: 'app-links', label: 'Incoming links', icon: Link2, scope: 'app', feature: 'links' },
  { id: 'app-privacy', label: 'Privacy', icon: Lock, scope: 'app', feature: 'lock' },
  { id: 'app-update', label: 'App update', icon: RefreshCw, scope: 'app', feature: 'update' },
  { id: 'backend-update', label: 'Update', icon: RefreshCw, scope: 'ui' },
  { id: 'install', label: 'Browser extension / App', icon: PackagePlus, scope: 'ui' },
  { id: 'plugins', label: 'Plugins', icon: Puzzle, scope: 'ui' },
  { id: 'context-menu', label: 'Context menu', icon: SquareMenu, scope: 'ui' },
  { id: 'mcp', label: 'MCP server', icon: Plug, scope: 'ui' },
  { id: 'jd-info', label: 'System info', icon: Info, scope: 'jd' },
  { id: 'extensions', label: 'Extensions', icon: Blocks, scope: 'jd' },
  { id: 'accounts', label: 'Accounts', icon: CreditCard, scope: 'jd' },
  { id: 'basic-auth', label: 'Basic authentication', icon: LockKeyhole, scope: 'jd' },
  { id: 'hosters', label: 'Hosters', icon: Globe, scope: 'jd' },
  { id: 'downloads', label: 'Downloads', icon: Download, scope: 'jd', category: 'downloads' },
  { id: 'linkgrabber', label: 'Linkgrabber', icon: Link2, scope: 'jd', category: 'linkgrabber' },
  { id: 'connection', label: 'Connection', icon: Network, scope: 'jd', category: 'connection' },
  { id: 'captcha', label: 'Captcha', icon: KeyRound, scope: 'jd', category: 'captcha' },
  { id: 'update', label: 'Updates', icon: RefreshCw, scope: 'jd', category: 'update' },
  { id: 'system', label: 'System', icon: Cog, scope: 'jd', category: 'system' }
]
// The group "App" only exists inside the apps, and only with what the app can do.
export const SECTIONS = ALL_SECTIONS.filter((s) => s.scope !== 'app' || (inApp && (!s.feature || appHas(s.feature))))

export const settingsSection = ref<string>(SECTIONS.find((s) => s.id === parseHash().section)?.id ?? SECTIONS[0].id)

// On a phone the settings are a list first, and a section opens as a page of its own. The URL tells which: "#settings" is the
// list, "#settings/downloads" the page (so the back button of the browser / the app goes from the page to the list).
const phoneQuery = window.matchMedia('(max-width: 640px)')
export const phone = ref(phoneQuery.matches)
phoneQuery.addEventListener('change', (e) => (phone.value = e.matches))
export const settingsOpen = ref(Boolean(parseHash().section))
