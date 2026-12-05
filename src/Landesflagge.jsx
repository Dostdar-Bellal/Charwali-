import { laender } from './spielerprofil.js'

const laendernamen = new Map(laender.map(({ code, name }) => [code, name]))
const flaggen = import.meta.glob('../node_modules/flag-icons/flags/4x3/*.svg', {
  eager: true,
  query: '?url&no-inline',
  import: 'default',
})

export default function Landesflagge({ code }) {
  const name = laendernamen.get(code)
  if (!name) return null

  return (
    <span className="spielerland">
      <img src={flaggen[`../node_modules/flag-icons/flags/4x3/${code.toLowerCase()}.svg`]}
        width="24" height="18" alt="" />
      <span>{name}</span>
    </span>
  )
}
