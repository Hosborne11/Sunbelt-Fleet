import { useEffect, useState } from 'react'
import { EyeOff, Link2, Plus, RotateCcw, X } from 'lucide-react'
import { iconFor } from '../lib/categoryIcons'
import { timeAgo } from '../lib/telematics'
import {
  dismissUnit, fetchDismissedUnits, fetchNewUnits, fetchUnlinkedAssets, linkAsset, SOURCE_SHORT, unitIconKey,
} from '../lib/linking'

const fmtDay = (iso) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })

// Machines your telematics feeds send that aren't in Fleet yet: add them, link them, or hide them
export default function NewMachinesDrawer({ onClose, onAdd, onChanged }) {
  const [units, setUnits] = useState([])
  const [hidden, setHidden] = useState([])
  const [showHidden, setShowHidden] = useState(false)
  const [unlinked, setUnlinked] = useState([])
  const [linkingId, setLinkingId] = useState(null) // unit whose "link to a machine" picker is open
  const [busy, setBusy] = useState(null)
  const [error, setError] = useState(null)
  const [loading, setLoading] = useState(true)

  async function load() {
    const [{ units: u, error: err }, h, a] = await Promise.all([fetchNewUnits(), fetchDismissedUnits(), fetchUnlinkedAssets()])
    setUnits(u)
    setHidden(h)
    setUnlinked(a)
    setError(err)
    setLoading(false)
  }
  useEffect(() => { load() }, [])

  async function run(id, fn) {
    setBusy(id)
    setError(null)
    try {
      await fn()
      await load()
      onChanged?.()
    } catch (e) {
      setError(e.message)
    }
    setBusy(null)
    setLinkingId(null)
  }

  return (
    <div className="fixed inset-0 z-40 flex justify-end bg-black/50" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-lg flex-col border-l border-graphite-700 bg-graphite-800"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between border-b border-graphite-700 px-5 py-4">
          <div>
            <h2 className="text-base font-semibold text-ink-100">New from telematics</h2>
            <p className="mt-0.5 text-xs text-ink-500">
              Machines John Deere, Hitachi, Bell or Hyundai are sending that aren't in Fleet yet
            </p>
          </div>
          <button onClick={onClose} className="rounded p-1 text-ink-500 hover:bg-graphite-700 hover:text-ink-100">
            <X size={18} />
          </button>
        </div>

        <div className="flex-1 space-y-3 overflow-y-auto px-5 py-4">
          {error && <p className="rounded border border-rust-500/30 bg-rust-500/10 px-3 py-2 text-sm text-rust-400">{error}</p>}
          {loading && <p className="text-sm text-ink-500">Loading…</p>}
          {!loading && units.length === 0 && (
            <p className="rounded border border-dashed border-graphite-600 px-4 py-8 text-center text-sm text-ink-500">
              Every machine the feeds are sending is in Fleet.
            </p>
          )}

          {units.map((u) => {
            const Icon = iconFor(unitIconKey(u))
            return (
              <div key={u.telematics_asset_id} className="rounded border border-graphite-700 bg-graphite-900/40 p-3">
                <div className="flex items-start gap-3">
                  <Icon size={28} strokeWidth={1.5} className="mt-0.5 shrink-0 text-ink-500" />
                  <div className="min-w-0 flex-1">
                    <div className="truncate text-sm font-medium text-ink-100" title={u.name}>{u.name}</div>
                    <div className="truncate text-xs text-ink-300">
                      {[u.make, u.model, u.deere_type].filter(Boolean).join(' · ')}
                    </div>
                    <div className="truncate font-mono text-xs text-ink-500">{u.serial_number}</div>
                    <div className="mt-1 text-[11px] text-ink-500">
                      {SOURCE_SHORT[u.source_code] || u.source_name} · first seen {fmtDay(u.first_seen_at)} ·
                      last report {timeAgo(u.last_seen_at)}
                    </div>
                  </div>
                </div>

                <div className="mt-3 flex flex-wrap items-center gap-2">
                  {u.match_asset_id ? (
                    <button
                      disabled={busy === u.telematics_asset_id}
                      onClick={() => run(u.telematics_asset_id, () => linkAsset(u.match_asset_id, u.telematics_asset_id))}
                      className="flex items-center gap-1.5 rounded bg-amber-400 px-3 py-1.5 text-sm font-medium text-graphite-950 hover:bg-amber-400/90 disabled:opacity-60"
                    >
                      <Link2 size={14} /> Link to {u.match_asset_number}
                    </button>
                  ) : (
                    <button
                      onClick={() => onAdd(u)}
                      className="flex items-center gap-1.5 rounded bg-amber-400 px-3 py-1.5 text-sm font-medium text-graphite-950 hover:bg-amber-400/90"
                    >
                      <Plus size={14} /> Add to Fleet
                    </button>
                  )}
                  <button
                    onClick={() => setLinkingId(linkingId === u.telematics_asset_id ? null : u.telematics_asset_id)}
                    className="flex items-center gap-1.5 rounded border border-graphite-600 px-3 py-1.5 text-sm text-ink-300 hover:text-ink-100"
                  >
                    <Link2 size={14} /> {u.match_asset_id ? 'Link to another machine' : 'Already in Fleet? Link it'}
                  </button>
                  <button
                    disabled={busy === u.telematics_asset_id}
                    onClick={() => run(u.telematics_asset_id, () => dismissUnit(u.telematics_asset_id))}
                    className="ml-auto flex items-center gap-1.5 rounded px-2 py-1.5 text-sm text-ink-500 hover:text-ink-100"
                    title="Hide this unit from the list (for machines you don't track in Fleet)"
                  >
                    <EyeOff size={14} /> Hide
                  </button>
                </div>

                {linkingId === u.telematics_asset_id && (
                  <div className="mt-2 flex items-center gap-2">
                    <select
                      defaultValue=""
                      className="input flex-1"
                      onChange={(e) => {
                        const id = e.target.value
                        if (id) run(u.telematics_asset_id, () => linkAsset(id, u.telematics_asset_id))
                      }}
                    >
                      <option value="" disabled>Pick the machine in Fleet…</option>
                      {unlinked.map((a) => (
                        <option key={a.asset_id} value={a.asset_id}>
                          {a.asset_number}{a.serial_number ? ` · ${a.serial_number}` : ''}
                        </option>
                      ))}
                    </select>
                  </div>
                )}
              </div>
            )
          })}

          {hidden.length > 0 && (
            <div className="pt-2">
              <button onClick={() => setShowHidden((v) => !v)} className="text-xs text-ink-500 hover:text-ink-100">
                {showHidden ? 'Hide' : 'Show'} hidden units ({hidden.length})
              </button>
              {showHidden && (
                <ul className="mt-2 divide-y divide-graphite-800 rounded border border-graphite-800">
                  {hidden.map((h) => (
                    <li key={h.telematics_asset_id} className="flex items-center justify-between gap-2 px-3 py-2 text-sm">
                      <div className="min-w-0">
                        <div className="truncate text-ink-300">{h.name}</div>
                        <div className="truncate font-mono text-xs text-ink-500">
                          {SOURCE_SHORT[h.source_code] || h.source_name} · {h.serial_number}
                        </div>
                      </div>
                      <button
                        disabled={busy === h.telematics_asset_id}
                        onClick={() => run(h.telematics_asset_id, () => dismissUnit(h.telematics_asset_id, false))}
                        className="flex shrink-0 items-center gap-1 rounded px-2 py-1 text-xs text-ink-500 hover:text-ink-100"
                      >
                        <RotateCcw size={13} /> Restore
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
