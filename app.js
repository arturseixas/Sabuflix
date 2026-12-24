const $ = selector => document.querySelector(selector)
const movies = [
  ['0816692','Interestelar',2014],
  ['1877830','Batman',2022],
  ['3783958','La La Land',2016]
]
const screens = ['Início','Detalhes do filme','Coleção']
let current = 0, slide = 0
movies.forEach(([id,title],i)=>{
  if(i){
    const image = new Image()
    image.hidden = true
    image.alt = ''
    image.src = id+'.webp'
    $('.scene').append(image)
  }
  const dot = document.createElement('button')
  dot.ariaLabel = title
  dot.onclick = ()=>showMovie(i)
  $('.dots').append(dot)
})
function showMovie(index){
  current = (index+movies.length)%movies.length
  movies.forEach((_,i)=>{
    $('.scene').children[i].hidden = i!==current
    $('.dots').children[i].setAttribute('aria-pressed',i===current)
  })
  const [,title,year] = movies[current]
  $('.controls span').innerHTML = title+' <small>'+year+'</small>'
}
showMovie(0)
document.querySelectorAll('.controls .film button').forEach((btn,i)=>btn.onclick=()=>showMovie(current+(i?1:-1)))
const modal = $('dialog')
screens.forEach((name,i)=>{
  const button = document.createElement('button')
  button.innerHTML = '<img src="tela'+i+'.webp" alt="">'+name
  button.onclick = ()=>{
    preview(i)
    modal.showModal()
  }
  $('.gallery').append(button)
})
function preview(index){
  slide = (index+screens.length)%screens.length
  $('dialog img').src = 'tela'+slide+'.webp'
  $('dialog img').alt = screens[slide]
  $('dialog span').textContent = screens[slide]
}
$('dialog>button').onclick = ()=>modal.close()
modal.onclick = e=>{if(e.target===modal)modal.close()}
document.querySelectorAll('dialog .film button').forEach((btn,i)=>btn.onclick=()=>preview(slide+(i?1:-1)))
modal.onkeydown = e=>{
  if(e.key==='ArrowLeft')preview(slide-1)
  if(e.key==='ArrowRight')preview(slide+1)
}

// Windows e Android são publicados em lançamentos separados.
async function updateDownloads(){
  const buttons = [...document.querySelectorAll('.downloads a')]
  const formats = [/\.exe$/i, /\.apk$/i]
  const latest = [null, null]
  let url = 'https://api.github.com/repos/arturseixas/Sabuflix/releases?per_page=100'
  while(url){
    const response = await fetch(url,{cache:'no-cache',signal:AbortSignal.timeout(10000)})
    if(!response.ok) throw Error('GitHub '+response.status)
    const releases = await response.json()
    for(const release of releases){
      if(release.draft || release.prerelease || !release.published_at) continue
      const date = Date.parse(release.published_at)
      formats.forEach((format,i)=>{
        if(latest[i] && latest[i].date>=date) return
        const file = release.assets.find(asset=>asset.state==='uploaded' && format.test(asset.name))
        if(file) latest[i] = {date,file}
      })
    }
    buttons.forEach((button,i)=>{
      if(!latest[i]) return
      button.href = latest[i].file.browser_download_url
      button.title = latest[i].file.name
    })
    if(latest.every(Boolean)) break
    url = response.headers.get('link')?.match(/<([^>]+)>; rel="next"/)?.[1]
  }
}
function refreshDownloads(){
  updateDownloads().catch(()=>console.warn('Consulta de versões indisponível.'))
}
refreshDownloads()
window.addEventListener('pageshow',event=>{if(event.persisted) refreshDownloads()})
document.addEventListener('visibilitychange',()=>{if(!document.hidden) refreshDownloads()})
