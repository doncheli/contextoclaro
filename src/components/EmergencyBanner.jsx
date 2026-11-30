import { useState } from 'react'
import { AlertTriangle, ChevronRight, X } from 'lucide-react'

/**
 * Banner de emergencia (terremoto Colombia 2026) que enlaza al registro de
 * personas desaparecidas. Es un enlace de navegación completa a /terremoto/
 * (página estática autocontenida, desacoplada del SPA → alta disponibilidad).
 * Dismissible y persistido en localStorage.
 */
const DISMISS_KEY = 'cc_emergency_terremoto_co_dismissed'

export default function EmergencyBanner() {
  const [hidden, setHidden] = useState(() => {
    try { return localStorage.getItem(DISMISS_KEY) === '1' } catch { return false }
  })

  if (hidden) return null

  const dismiss = (e) => {
    e.preventDefault()
    e.stopPropagation()
    try { localStorage.setItem(DISMISS_KEY, '1') } catch { /* noop */ }
    setHidden(true)
  }

  return (
    <div
      className="w-full border-b border-red-900/50"
      style={{ background: 'linear-gradient(90deg,#7a1f1c,#b8332c)' }}
      role="region"
      aria-label="Emergencia: terremoto en Colombia"
    >
      <a
        href="/terremoto/"
        className="max-w-7xl mx-auto flex items-center gap-3 px-4 sm:px-6 lg:px-8 py-2.5 text-white group"
      >
        <span className="shrink-0 inline-flex items-center gap-1.5 font-bold text-xs uppercase tracking-wider">
          <AlertTriangle size={15} strokeWidth={2.5} />
          <span className="hidden sm:inline">Emergencia</span>
        </span>
        <span className="flex-1 min-w-0 text-sm leading-snug">
          <span className="font-bold">Terremoto M7.4 en Colombia.</span>{' '}
          <span className="text-white/90">Registro de personas desaparecidas: reporta, busca y confirma si tu familiar fue encontrado.</span>
        </span>
        <span className="shrink-0 inline-flex items-center gap-1 font-bold text-sm bg-white/15 group-hover:bg-white/25 transition-colors rounded-full px-3 py-1.5">
          <span className="hidden sm:inline">Ver desaparecidos</span>
          <span className="sm:hidden">Ver</span>
          <ChevronRight size={16} strokeWidth={2.5} />
        </span>
        <button
          onClick={dismiss}
          aria-label="Cerrar aviso de emergencia"
          className="shrink-0 p-1 rounded-md hover:bg-white/20 transition-colors"
        >
          <X size={16} strokeWidth={2.5} />
        </button>
      </a>
    </div>
  )
}
