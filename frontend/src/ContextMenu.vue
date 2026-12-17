<script setup lang="ts">
import { ArchiveRestore, BrushCleaning, CircleCheck, Flag, KeyRound, Lock, RotateCcw, SkipForward, Check, ArrowDown, ArrowDownToLine, ArrowUp, ArrowUpToLine, Folder, FolderOutput, OctagonPause, Layers, Link2, Merge, PackagePlus, Pencil, Play, Power, PowerOff, ArrowDownAZ, Server, Shuffle, Split, Square, Trash2 } from '@lucide/vue'
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import PriorityMark from './PriorityMark.vue'
import { menuEntryOn as on } from './menuConfig'
import { multiple } from './devices'
import { addArchivePassword, isMulti, checkOnline, cleanupItem, closeMenu, resumeItem, setDownloadPassword, setPriority, menu, revealItem, scrollIgnored, menuArchives, menuArchivesPending, mergePackages, moveToDownloads, moveToEdge, removeItem, resetItem, startDownload, startFolder, startExtractFolder, startMoveToDevice, startExtraction, startRename, toggleStopMark, toggleArchiveSetting, interleaveHosts, sortLinks, splitBlocked, splitByHost, startShowLinks, startVariants, toggleEnabled } from './itemActions'

const target = computed(() => menu.value?.target)
// Phone: what the list hides (status, speed, size, ...) for a single download, live.
const details = computed(() => (target.value?.selectedLinkIds ? null : (target.value?.details?.() ?? null)))
const statusTone = (kind: string) => (kind === 'running' ? 'on' : ['finished', 'extracted'].includes(kind) ? 'ok' : ['idle-error', 'extract-failed'].includes(kind) ? 'err' : '')
// Starting only makes sense for what is waiting: not for a running or a finished download (JD has no per-download pause).
// A running download is stopped by disabling it: JD aborts it then. That entry takes the place of "Start".
const stopsRunning = computed(() => target.value?.area === 'downloads' && target.value.running === true && target.value.enabled)
// Resume takes skipped links back into the queue: nothing to do for a finished one.
const canResume = computed(() => target.value?.area === 'downloads' && !target.value.finished)
const canStart = computed(() => target.value?.area === 'downloads' && !target.value.running && !target.value.finished)

// Keep the menu inside the viewport: it is placed at the pointer first, then moved by its measured size.
const menuEl = ref<HTMLElement | null>(null)
// Phones: the menu slides in from the bottom edge at full width instead of opening at the pointer.
const phoneQuery = window.matchMedia('(max-width: 640px)')
const sheet = ref(phoneQuery.matches)
const onPhoneChange = () => (sheet.value = phoneQuery.matches)
const position = ref<{ left: string; top: string; visibility?: 'hidden' }>({ left: '0px', top: '0px', visibility: 'hidden' })
watch(
  menu,
  async (m) => {
    if (!m) return
    if (sheet.value) {
      // Page padding for the sheet, so the item can be scrolled above it; then bring the item into the free part.
      await nextTick()
      const height = menuEl.value?.offsetHeight ?? 0
      document.documentElement.style.setProperty('--sheet-h', `${height}px`)
      revealItem(m.target, window.innerHeight - height - 8)
      return
    }
    position.value = { left: `${m.x}px`, top: `${m.y}px`, visibility: 'hidden' }
    await nextTick()
    const width = menuEl.value?.offsetWidth ?? 240
    const height = menuEl.value?.offsetHeight ?? 0
    position.value = {
      left: Math.max(8, Math.min(m.x, window.innerWidth - width - 8)) + 'px',
      top: Math.max(8, Math.min(m.y, window.innerHeight - height - 8)) + 'px'
    }
  },
  { immediate: true }
)

// Archive settings: checked when every archive of the item has it on.
const archiveOptions = [
  { key: 'autoExtract', label: 'Extract after download' },
  { key: 'removeFilesAfterExtraction', label: 'Delete archives after extraction' },
  { key: 'removeDownloadLinksAfterExtraction', label: 'Remove links after extraction' }
] as const
// Placeholders (disabled) while the lookup runs keep the menu from changing size when its answer arrives.
const hasArchiveEntries = computed(() => menuArchives.value.length > 0 || menuArchivesPending.value)
const canExtract = computed(() => menuArchives.value.some((a) => a.complete))
const archiveOn = (key: (typeof archiveOptions)[number]['key']) => menuArchives.value.length > 0 && menuArchives.value.every((a) => a.settings[key])

const onKey = (e: KeyboardEvent) => e.key === 'Escape' && closeMenu()
// The sheet scrolls on its own, and the address bar of a phone browser fires resize events: neither may close it.
const onScroll = (e: Event) => !scrollIgnored() && !(e.target as Element | null)?.classList?.contains?.('marquee') && !menuEl.value?.contains(e.target as Node) && closeMenu()
watch(menu, (m) => !m && document.documentElement.style.removeProperty('--sheet-h'))
const onResize = () => !sheet.value && closeMenu()
onMounted(() => {
  window.addEventListener('keydown', onKey)
  window.addEventListener('blur', closeMenu)
  window.addEventListener('resize', onResize)
  window.addEventListener('scroll', onScroll, true)
  phoneQuery.addEventListener('change', onPhoneChange)
})
onUnmounted(() => {
  window.removeEventListener('keydown', onKey)
  window.removeEventListener('blur', closeMenu)
  window.removeEventListener('resize', onResize)
  window.removeEventListener('scroll', onScroll, true)
  phoneQuery.removeEventListener('change', onPhoneChange)
})
</script>

<template>
  <div v-if="menu && target" class="backdrop" :class="{ sheet }" @click="closeMenu" @contextmenu.prevent="closeMenu">
    <ul ref="menuEl" class="menu" :class="{ sheet }" :style="sheet ? undefined : position" role="menu" @click.stop @contextmenu.prevent.stop>
      <li v-if="sheet" class="title" role="presentation"><PriorityMark :priority="target.priority" :size="14" />{{ target.name }}</li>
      <li v-if="stopsRunning">
        <button type="button" role="menuitem" @click="toggleEnabled(target)">
          <Square :size="15" /> Disable / Stop{{ target.selectedLinkIds ? ` ${target.selectedLinkIds.length} selected` : '' }}
        </button>
      </li>
      <li v-if="canStart">
        <button type="button" role="menuitem" @click="startDownload(target)">
          <Play :size="15" /> Start download
        </button>
      </li>
      <li v-if="on('stopMark') && target.area === 'downloads' && !target.finished && !target.selectedLinkIds">
        <button type="button" role="menuitem" @click="toggleStopMark(target)">
          <OctagonPause :size="15" style="color: #e0a030" /> {{ target.stopMarked ? 'Remove stop mark' : 'Set stop mark here' }}
        </button>
      </li>
      <li v-if="on('resume') && canResume">
        <button type="button" role="menuitem" @click="resumeItem(target)">
          <SkipForward :size="15" /> Resume
        </button>
      </li>
      <li v-if="on('extract') && hasArchiveEntries">
        <button type="button" role="menuitem" :disabled="!canExtract" :title="canExtract ? undefined : 'Not all parts are downloaded yet'" @click="startExtraction(target)">
          <ArchiveRestore :size="15" /> Extract now
        </button>
      </li>
      <li v-if="target.area === 'linkgrabber'">
        <button type="button" role="menuitem" @click="moveToDownloads(target)">
          <PackagePlus :size="15" /> Add to downloads
        </button>
      </li>
      <li v-if="target.kind === 'link' && target.hasVariants && !target.selectedLinkIds">
        <button type="button" role="menuitem" @click="startVariants(target)">
          <Layers :size="15" /> Choose variants…
        </button>
      </li>
      <li v-if="target.mergeIds && target.mergeIds.length > 1">
        <button type="button" role="menuitem" @click="mergePackages(target)">
          <Merge :size="15" /> Merge {{ target.mergeIds.length }} packages here
        </button>
      </li>
      <li v-if="stopsRunning || canStart || target.area === 'linkgrabber' || (target.mergeIds && target.mergeIds.length > 1) || (on('stopMark') && target.area === 'downloads' && !target.finished && !target.selectedLinkIds) || (on('resume') && canResume) || (on('extract') && hasArchiveEntries)" class="sep" role="separator" />
      <li v-if="on('rename')">
        <button type="button" role="menuitem" :disabled="isMulti(target)" :title="isMulti(target) ? 'Only one item can be renamed at a time' : undefined" @click="startRename(target)">
          <Pencil :size="15" /> Rename <kbd>F2</kbd>
        </button>
      </li>
      <li v-if="on('showLinks')">
        <button type="button" role="menuitem" @click="startShowLinks(target)">
          <Link2 :size="15" /> {{ target.kind === 'package' ? 'Show download links…' : 'Show download link…' }}
        </button>
      </li>
      <li v-if="!stopsRunning">
        <button type="button" role="menuitem" @click="toggleEnabled(target)">
          <component :is="target.enabled ? PowerOff : Power" :size="15" /> {{ target.enabled ? 'Disable' : 'Enable' }}{{ target.selectedLinkIds ? ` ${target.selectedLinkIds.length} selected` : '' }}
        </button>
      </li>
      <li v-if="on('checkOnline')">
        <button type="button" role="menuitem" @click="checkOnline(target)">
          <CircleCheck :size="15" /> Check online status
        </button>
      </li>
      <li v-if="on('downloadPassword')">
        <button type="button" role="menuitem" :disabled="target.started" :title="target.started ? 'JD only uses it before the download has started' : undefined" @click="setDownloadPassword(target)">
          <KeyRound :size="15" /> Set download password…
        </button>
      </li>
      <li v-if="on('priority')">
        <button type="button" role="menuitem" @click="setPriority(target)">
          <Flag :size="15" /> Set priority…
        </button>
      </li>
      <li v-if="on('folder') && target.kind === 'package'">
        <button type="button" role="menuitem" @click="startFolder(target)">
          <Folder :size="15" /> Change download folder…
        </button>
      </li>
      <li v-if="on('moveToDevice') && target.kind === 'package' && multiple && !target.finished && !isMulti(target)">
        <button type="button" role="menuitem" @click="startMoveToDevice(target)">
          <Server :size="15" /> Move to device…
        </button>
      </li>
      <li v-if="on('split') && target.kind === 'package'">
        <button type="button" role="menuitem" :disabled="!!splitBlocked(target)" :title="splitBlocked(target)" @click="splitByHost(target)">
          <Split :size="15" /> Split by host…
        </button>
      </li>
      <li v-if="on('interleave') && target.kind === 'package' && (target.hostCount ?? 0) > 1">
        <button type="button" role="menuitem" @click="interleaveHosts(target)">
          <Shuffle :size="15" /> Interleave hosters…
        </button>
      </li>
      <li v-if="on('sort') && target.kind === 'package'">
        <button type="button" role="menuitem" @click="sortLinks(target)">
          <ArrowDownAZ :size="15" /> Sort links alphabetically
        </button>
      </li>
      <template v-if="hasArchiveEntries && (on('archiveOptions') || on('extractFolder') || on('archivePassword'))">
        <li class="sep" role="separator" />
        <li v-if="on('extractFolder')">
          <button type="button" role="menuitem" :disabled="menuArchivesPending" @click="startExtractFolder(target)">
            <FolderOutput :size="15" /> Set extraction folder…
          </button>
        </li>
        <li v-if="on('archivePassword')">
          <button type="button" role="menuitem" @click="addArchivePassword(target)">
            <Lock :size="15" /> Add archive password…
          </button>
        </li>
        <template v-if="on('archiveOptions')">
        <li v-for="opt in archiveOptions" :key="opt.key">
          <button type="button" role="menuitemcheckbox" :disabled="menuArchivesPending" :aria-checked="archiveOn(opt.key)" @click="toggleArchiveSetting(target, opt.key)">
            <span class="box"><Check v-if="archiveOn(opt.key)" :size="13" /></span> {{ opt.label }}
          </button>
        </li>
        </template>
      </template>
      <template v-if="on('move')">
      <li class="sep" role="separator" />
      <li>
        <button type="button" role="menuitem" @click="moveToEdge(target, 'up')">
          <ArrowUp :size="15" /> Move up
        </button>
      </li>
      <li>
        <button type="button" role="menuitem" @click="moveToEdge(target, 'down')">
          <ArrowDown :size="15" /> Move down
        </button>
      </li>
      <li>
        <button type="button" role="menuitem" @click="moveToEdge(target, 'top')">
          <ArrowUpToLine :size="15" /> Move to top
        </button>
      </li>
      <li>
        <button type="button" role="menuitem" @click="moveToEdge(target, 'bottom')">
          <ArrowDownToLine :size="15" /> Move to bottom
        </button>
      </li>
      </template>
      <li class="sep" role="separator" />
      <li v-if="on('cleanup')">
        <button type="button" role="menuitem" @click="cleanupItem(target)">
          <BrushCleaning :size="15" /> Clean up…
        </button>
      </li>
      <li v-if="on('reset') && target.area === 'downloads'">
        <button type="button" role="menuitem" class="danger" @click="resetItem(target)">
          <RotateCcw :size="15" /> Reset…
        </button>
      </li>
      <li>
        <button type="button" role="menuitem" class="danger" @click="removeItem(target)">
          <Trash2 :size="15" /> Remove… <kbd>Del</kbd>
        </button>
      </li>
      <li v-if="sheet && details" class="details" role="presentation">
        <div class="status" :class="statusTone(details.status.kind)">{{ details.status.text }}</div>
        <div class="grid">
          <span v-for="item in details.items" :key="item.label" class="item" :title="item.label">
            <component :is="item.icon" :size="15" :aria-label="item.label" /><b>{{ item.value }}</b>
          </span>
        </div>
      </li>
    </ul>
  </div>
</template>

<style scoped>
.backdrop { position: fixed; inset: 0; z-index: 200; }
.menu { position: fixed; box-sizing: border-box; width: 240px; margin: 0; padding: 6px; list-style: none; background: var(--card); border: 1px solid var(--border); border-radius: 10px; box-shadow: 0 8px 28px rgba(0, 0, 0, 0.35); }
button { display: flex; align-items: center; gap: 10px; width: 100%; padding: 8px 10px; background: none; border: 0; border-radius: 6px; color: var(--text); font: inherit; text-align: left; cursor: pointer; }
@media (hover: hover) { button:hover:not(:disabled) { background: var(--hover); } } /* touch keeps :hover after a tap and looked like a marked entry */
button:active:not(:disabled) { background: var(--hover); }
button:disabled { opacity: 0.4; cursor: default; }
button.danger:hover:not(:disabled), button.danger:active:not(:disabled) { color: #d14343; }
.sep { height: 1px; margin: 4px 6px; background: var(--border); }
.box { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 15px; height: 15px; border: 1px solid var(--border); border-radius: 4px; }
.title { padding: 6px 10px 10px; color: var(--muted); font-size: 0.85rem; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
/* Pinned to the bottom edge of the sheet (the entries scroll above it), over the padding of the sheet. */
.details { position: sticky; bottom: calc(-10px - env(safe-area-inset-bottom)); margin: 6px -8px calc(-10px - env(safe-area-inset-bottom)); padding: 8px 18px calc(10px + env(safe-area-inset-bottom)); background: var(--card); border-top: 1px solid var(--border); font-size: 0.85rem; }
.details .status { margin-bottom: 8px; font-weight: 600; color: var(--muted); overflow-wrap: anywhere; }
.details .status.on { color: var(--accent); }
.details .status.ok { color: var(--ok); }
.details .status.err { color: #d14343; }
.details .grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px 14px; }
.details .item { display: flex; align-items: center; gap: 7px; min-width: 0; color: var(--muted); }
.details .item svg { flex: none; }
.details .item b { min-width: 0; color: var(--text); font-weight: 500; font-variant-numeric: tabular-nums; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
/* No blur: the item the menu acts on stays visible above the sheet (moving it up / down is watched live). */
.backdrop.sheet { background: rgba(0, 0, 0, 0.2); animation: fade 0.2s ease-out; }
.menu.sheet {
  left: 0; right: 0; bottom: 0; width: 100%; max-height: 50vh; max-height: 50dvh; overflow-y: auto; overscroll-behavior: contain;
  padding: 10px 8px calc(10px + env(safe-area-inset-bottom)); border-width: 1px 0 0; border-radius: 16px 16px 0 0;
  animation: slide-up 0.22s ease-out;
}
.menu.sheet button { padding: 11px 12px; }
@keyframes slide-up { from { transform: translateY(100%); } }
@keyframes fade { from { opacity: 0; } }
@media (prefers-reduced-motion: reduce) { .menu.sheet, .backdrop.sheet { animation: none; } }
kbd { margin-left: auto; color: var(--muted); font: inherit; font-size: 0.75rem; }
@media (any-hover: none) { kbd { display: none; } } /* touch only: no keyboard shortcuts to point out */
</style>
