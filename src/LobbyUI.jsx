export const en = new URLSearchParams(location.search).get('lang') === 'en'
const paths = {
  admin:'M12 2 3 6v6q1 7 9 10 8-3 9-10V6Z M8 12l3 3 5-6',
  wheel:'M12 2a10 10 0 1 0 .01 0M12 2v20M2 12h20M5 5l14 14M5 19 19 5',
  ad:'M3 6h18v13H3z M9 10l5 3-5 3z M3 6l3-4m3 4 3-4m3 4 3-4',
  video:'M6 5H18Q22 5 22 12T18 19H6Q2 19 2 12T6 5Z M10 9l5 3-5 3Z',
  code:'M2 5h20v14H2z M2 6l10 8L22 6',
  chat:'M3 4h18v13H10l-6 4v-4H3Z M7 9h10M7 13h6',
  train:'M12 3v4M5 7h14q2 0 2 2v9H3V9q0-2 2-2Z M8 11v2m8-2v2m-6 3h4',
  tables:'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z'
}
export function Icon({id}) {
  return <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" strokeLinecap="round"><path d={paths[id]}/></svg>
}
