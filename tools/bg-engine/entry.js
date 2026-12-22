import {simulateBattle,prepareBattleCardsData} from '@firestone-hs/simulate-bgs-battle'
import {AllCardsService} from '@firestone-hs/reference-data'
let cards=new AllCardsService()
globalThis.loadCards = data=>cards.initializeCardsDbFromCards(data)
globalThis.battle = x=>{
 const it=simulateBattle(x,cards,prepareBattleCardsData(x,cards))
 let r
 do {r=it.next()} while(!r.done)
 return JSON.stringify(r.value)
}
