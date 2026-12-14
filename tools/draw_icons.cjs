// Original map glyphs. Run with Node and sharp. Coordinates are in a 48-unit square.
const fs = require('node:fs')
const path = require('node:path')
const sharp = require('sharp')
const output = process.argv[2]
if (!output) throw Error('Specify a destination directory')
fs.mkdirSync(output, {recursive: true})

const ink = '#392439'
const gold = 'url(#gold)'
const wood = 'url(#wood)'
const red = 'url(#red)'
const leaf = 'url(#leaf)'
const shades = {
  gold: ['#fffbaa', '#ffcb3e', '#eb840f'],
  wood: ['#ffcd81', '#c56b2d', '#893a20'],
  red: ['#ff8969', '#e33733', '#8e1c34'],
  leaf: ['#d4ff74', '#61c64e', '#168561'],
  blue: ['#e5fcff', '#66d7f7', '#3466bc'],
  clay: ['#ffe594', '#dd9551', '#93482c'],
  pink: ['#ffebfe', '#ff8ad1', '#cf448d']
}
const defs = Object.entries(shades).map(([id, [a,b,c]]) =>
  `<linearGradient id="${id}" x2="0" y2="1"><stop stop-color="${a}"/><stop offset=".53" stop-color="${b}"/><stop offset="1" stop-color="${c}"/></linearGradient>`).join('')
const shape = (d, fill, sw=0, stroke=ink) => `<path d="${d}" fill="${fill}" stroke="${stroke}" stroke-width="${sw}"/>`
const line = (d, color=ink, sw=2) => shape(d,'none',sw,color)
const dot = (x,y,r,fill) => `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}"/>`
const glyphs = {}
function glyph(name, d, fill, details) {
  glyphs[name] = shape(d,ink,8,'#fff9e6')+shape(d,fill,4)+details
}
glyph('mini-medal','M24 5a19 19 0 1 0 .01 0Z',gold,
  dot(24,24,15.4,'#b86507')+dot(24,24.8,13.9,'#f59c09')+
  shape('M24 10 28.3 19 38 20.5 31 27.2 32.8 37 24 32.2 15.2 37 17 27.2 10 20.5 19.7 19Z','#fff890',1.8,'#9a490d')+
  line('M10 16Q15 7 25 7','#ffffda',2.6)+line('M24 14 21 21 14 22','#fff',1.6))
glyph('chest','M6 22Q6 10 15 10H33Q42 10 42 22V36Q42 39 39 39H9Q6 39 6 36Z',red,
  line('M9 17Q10 12 16 12H32Q38 12 39 17','#ffc488',2.4)+
  shape('M10 23V20Q10 12 14 10H19Q15 14 15 21V38H10ZM38 23V20Q38 12 34 10H29Q33 14 33 21V38H38Z',gold,1.4,'#773222')+
  line('M6 23H42M7 37H41','#592334',3.5)+line('M7 21H41M9 37H39','#ffcb40',2.1)+
  shape('M18 20H30V28Q24 35 18 28Z',gold,2.1)+dot(24,24.5,2,ink)+line('M24 25V28',ink,2.5))

// Square silhouette and pale cross-braces stay distinct at 18 px and in grayscale.
const braces = 'M12 12 36 36M12 36 36 12'
glyph('crate','M8 8H40V40H8Z',wood,
  shape('M12 12H36V36H12Z','#763e26',2.4,ink)+
  line('M24 13V35M13 24H35','#512d24',1.8)+
  line(braces,ink,7.8)+line(braces,'#ffc06a',5.1)+
  line('M12 11 36 35M12 35 36 11','#fff0b5',1.8)+
  line('M9 9H39M9 10V38','#ffe3a8',1.8)+line('M10 39H39V10','#a5552c',1.8)+
  [10,38].map(x => dot(x,10,1.3,ink)+dot(x,38,1.3,ink)).join(''))
glyph('lifebud','M8 31Q4 22 13 19Q9 10 19 13Q24 0 30 13Q39 9 36 19Q46 22 39 31L42 34Q35 42 24 40Q13 42 6 34Z',leaf,
  shape('M24 35Q13 38 14 31C4 30 5 20 13 19Q9 8 19 13Q24 0 30 13Q40 10 36 19C44 18 45 30 34 31Q35 38 24 35Z','url(#pink)',2,'#88365c')+
  line('M12 23Q20 23 24 32Q27 24 37 23M18 16 24 24 30 16','#d44280',2.5)+dot(24,24,6,'#ffcd36')+dot(23,22,3,'#fff599'))
glyph('leaf','M6 39 11 30Q6 12 41 7Q42 39 17 36L10 42Z',leaf,
  shape('M14 28Q17 14 37 11L15 31Z','#e5ff9d')+line('M9 39Q20 24 35 15M20 26 20 19M22 25 31 25','#195634',3))
glyph('ore','M6 29 11 17 17 19 24 6 34 11 41 29 35 38 18 41Z','url(#blue)',
  shape('M17 19 24 6 34 11 25 24Z','#c1fcff')+shape('M25 24 34 11 40 29 28 36Z','#448add')+
  shape('M6 29 11 17 22 26 18 41Z','#7edcea',2,'#284377')+line('M17 19 25 24 34 11M25 24 28 36 40 29','#293e77',2.2)+line('M23 14 26 9 30 11','#fff',2.8))
glyph('bag','M16 17 11 8Q18 6 24 10Q30 6 37 8L31 17C43 29 46 41 25 41S4 30 16 17Z','url(#clay)',
  shape('M17 19Q3 36 20 38Q12 32 22 19Z','#fff2a8')+line('M16 16H32','#623b26',5)+line('M17 15H31','#ffdb78',2)+
  line('M24 17 20 24M25 16 31 22','#6e3824',2.3))
glyph('root','M13 39 16 29 10 26 13 19 19 20Q7 20 7 7Q19 6 23 15Q28 4 40 8Q39 20 29 21L36 28 33 32 27 29 25 40 20 42 20 32Z','url(#clay)',
  shape('M8 8Q20 6 23 18Q10 21 8 8ZM25 19Q28 6 39 9Q38 20 25 19Z',leaf,1.8,'#36572e')+
  line('M19 22 25 20M16 26 22 25','#fff1b2',2.4))
glyph('pot','M12 8H36V14L32 17C50 28 37 42 24 41C11 42 -2 28 16 17L12 14Z','url(#clay)',
  line('M12 13H36M15 18H33M9 28H39','#6d3428',3)+line('M9 25H39','#ffec99',3)+dot(16,23,2,'#fff'))
glyph('bottle','M17 7H31V12L29 14V19C50 31 34 42 24 42S-2 31 19 19V14L17 12Z','url(#blue)',
  shape('M12 29Q19 25 25 29T37 29Q35 40 24 40Q13 39 12 29','#2979c1')+line('M17 12H31',ink,3)+line('M22 16V21L16 26','#fff',3))
glyph('barrel','M12 7H36Q45 24 36 41H12Q3 24 12 7Z',wood,
  line('M19 8Q15 24 19 40M29 8Q33 24 29 40','#72321f',2.5)+line('M10 15H38M10 33H38',ink,6)+line('M10 14H38M10 32H38','#b5c6cd',3))
glyph('dresser','M7 8H41V13H39V40H9V13H7Z',wood,
  line('M9 14H39M9 26H39M24 14V26M9 37H39',ink,2.5)+dot(18,20,2.1,'#ffdd76')+dot(30,20,2.1,'#ffdd76')+line('M21 31H27','#ffdd76',3))
glyph('book','M10 9 37 6 39 35 13 41Q7 41 7 35V15Q7 11 10 9Z',red,
  shape('M12 33 38 28 39 35 13 40Q6 39 12 33Z','#fff2bd',2)+line('M15 10V30M20 17 32 15M20 22 29 20','#ffd869',2.8))

async function build() {
  for (const [id, art] of Object.entries(glyphs)) {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="384" height="384" viewBox="0 0 48 48" stroke-linejoin="round" stroke-linecap="round"><defs>${defs}</defs>${art}</svg>`
    await sharp(Buffer.from(svg)).resize(96,96).png().toFile(path.join(output, id+'.png'))
  }
}
build().catch(error => { console.error(error);process.exitCode=1 })
