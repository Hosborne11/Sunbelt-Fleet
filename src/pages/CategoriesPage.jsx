import { useEffect, useRef, useState } from 'react'
import { ChevronDown, Plus, Trash2 } from 'lucide-react'
import { supabase } from '../lib/supabase'
import { ICONS, ICON_LABELS, iconFor, iconKeyForName } from '../lib/categoryIcons'

// Button showing the current icon; opens a grid of every icon to choose from
function IconPicker({ value, fallbackName, onChange, align = 'right' }) {
  const [open, setOpen] = useState(false)
  const ref = useRef(null)
  useEffect(() => {
    if (!open) return undefined
    const close = (e) => { if (ref.current && !ref.current.contains(e.target)) setOpen(false) }
    document.addEventListener('mousedown', close)
    return () => document.removeEventListener('mousedown', close)
  }, [open])
  const Icon = iconFor(value, fallbackName)
  return (
    <div ref={ref} className="relative">
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        className="flex h-9 items-center gap-1.5 rounded border border-graphite-600 px-2 text-ink-300 hover:border-graphite-500 hover:text-ink-100"
        title="Change icon"
      >
        <Icon size={20} strokeWidth={1.75} />
        <ChevronDown size={13} className="text-ink-500" />
      </button>
      {open && (
        <div className={`absolute ${align === 'left' ? 'left-0' : 'right-0'} z-20 mt-1 grid w-72 grid-cols-3 gap-1 rounded border border-graphite-600 bg-graphite-800 p-2 shadow-xl`}>
          {Object.keys(ICONS).map((key) => {
            const Opt = ICONS[key]
            const active = key === value
            return (
              <button
                key={key}
                type="button"
                onClick={() => { onChange(key); setOpen(false) }}
                className={`flex flex-col items-center gap-1 rounded px-1 py-2 text-[11px] leading-tight ${
                  active ? 'bg-amber-400/15 text-amber-400' : 'text-ink-300 hover:bg-graphite-700 hover:text-ink-100'
                }`}
              >
                <Opt size={24} strokeWidth={1.75} />
                <span className="text-center">{ICON_LABELS[key] || key}</span>
              </button>
            )
          })}
        </div>
      )}
    </div>
  )
}

export default function CategoriesPage() {
  const [categories, setCategories] = useState([])
  const [name, setName] = useState('')
  const [icon, setIcon] = useState(null)
  const [error, setError] = useState(null)

  async function load() {
    const { data, error: err } = await supabase
      .from('equipment_categories')
      .select('*')
      .order('sort_order')
    if (err) setError(err.message)
    setCategories(data || [])
  }

  useEffect(() => {
    load()
  }, [])

  // Until an icon is picked, suggest one from the name as it's typed
  const newIcon = icon || iconKeyForName(name) || 'box'

  async function addCategory(e) {
    e.preventDefault()
    if (!name.trim()) return
    const { error: err } = await supabase
      .from('equipment_categories')
      .insert({ name: name.trim(), icon: newIcon, sort_order: categories.length + 1 })
    if (err) {
      setError(err.message)
      return
    }
    setName('')
    setIcon(null)
    load()
  }

  async function changeIcon(c, key) {
    setCategories((list) => list.map((x) => (x.id === c.id ? { ...x, icon: key } : x)))
    const { error: err } = await supabase.from('equipment_categories').update({ icon: key }).eq('id', c.id)
    if (err) {
      setError(err.message)
      load()
    }
  }

  async function remove(id) {
    if (!window.confirm('Remove this category? Assets using it will become uncategorized.')) return
    await supabase.from('equipment_categories').delete().eq('id', id)
    load()
  }

  return (
    <div className="mx-auto h-full max-w-2xl overflow-y-auto px-6 py-8">
      <h1 className="text-xl font-semibold text-ink-100">Equipment categories</h1>
      <p className="mt-1 text-sm text-ink-500">
        The machine types, and the icon each one shows in the registry. Click an icon to change it.
      </p>

      <form onSubmit={addCategory} className="mt-6 flex gap-2">
        <input
          value={name}
          onChange={(e) => setName(e.target.value)}
          placeholder="Category name"
          className="input flex-1"
        />
        <IconPicker value={newIcon} onChange={setIcon} />
        <button
          type="submit"
          className="flex items-center gap-1.5 whitespace-nowrap rounded bg-amber-400 px-3.5 py-2 text-sm font-medium text-graphite-950 hover:bg-amber-400/90"
        >
          <Plus size={16} /> Add
        </button>
      </form>

      {error && <p className="mt-3 text-sm text-rust-400">{error}</p>}

      <ul className="mt-6 divide-y divide-graphite-800 border-t border-graphite-800">
        {categories.map((c) => {
          return (
            <li key={c.id} className="flex items-center justify-between gap-3 py-2">
              <div className="flex items-center gap-3 text-sm text-ink-100">
                <IconPicker value={c.icon} fallbackName={c.name} align="left" onChange={(key) => changeIcon(c, key)} />
                {c.name}
              </div>
              <div className="flex items-center gap-1.5">
                <button
                  onClick={() => remove(c.id)}
                  className="rounded p-1.5 text-ink-500 hover:bg-rust-500/10 hover:text-rust-400"
                  title="Remove category"
                >
                  <Trash2 size={15} />
                </button>
              </div>
            </li>
          )
        })}
        {categories.length === 0 && (
          <li className="py-6 text-center text-sm text-ink-500">No categories yet.</li>
        )}
      </ul>
    </div>
  )
}
