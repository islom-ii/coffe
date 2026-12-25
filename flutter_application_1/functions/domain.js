'use strict';
function check(ok,message){if(!ok)throw new Error(message)}
function price(lines,dishes,stops){
 check(Array.isArray(lines)&&lines.length&&lines.length<=100,'Проверьте корзину');
 return lines.map(l=>{
 const d=dishes.get(l.id);
 check(d&&!d.isHidden&&!stops.has(l.id),'Блюдо закончилось');
 check(Number.isInteger(l.n)&&l.n>=1&&l.n<=99,'Неверное количество');
 const keys=new Set(l.options||[]), modifiers=[];
 for(const g of d.modifierGroups||[]){
 const selected=g.options.filter(o=>keys.has(o.id));
 check((g.type!=='single'||selected.length<=1)&&(!g.required||selected.length),'Проверьте размер и добавки');
 for(const opt of selected){keys.delete(opt.id);modifiers.push(opt)}
 }
 check(!keys.size,'Добавка недоступна');
 const unit=modifiers.reduce((sum,o)=>sum+o.price,d.price);
 check(Number.isSafeInteger(unit)&&unit>0,'Проверьте цену');
 return {dishId:l.id,title:d.title,price:unit,quantity:l.n,modifiers,itemTotal:unit*l.n,done:false};
 });
}
function promo(p,sum,uid,now){
 check(p,'Промокод не найден');
 check(p.validTo>now,'Срок промокода истёк');
 check(sum>=p.minOrder,'Минимальная сумма '+p.minOrder+' сом');
 check(!p.usedBy.includes(uid),'Вы уже использовали этот промокод');
 check(p.usedCount<p.usageLimit,'Лимит промокода исчерпан');
 return Math.min(sum,p.type==='percent'?Math.floor(sum*p.value/100):p.value);
}
function rate(total){return total>=50000?10:total>=20000?7:5}
function canMove(o,u,uid,to){
 if(u.role==='guest')return uid===o.guestId&&o.status==='new'&&to==='cancelled';
 if(u.branchId!==o.branchId)return false;
 if(u.role==='admin')return (to==='cancelled'&&!['completed','cancelled'].includes(o.status))||
 (o.status==='new'&&to==='accepted')||(o.status==='ready'&&o.type!=='delivery'&&to==='completed');
 if(u.role==='kitchen')return (o.status==='accepted'&&to==='cooking')||(o.status==='cooking'&&to==='ready');
 return u.role==='courier'&&o.courierId===uid&&o.type==='delivery'&&((o.status==='ready'&&to==='onTheWay')||(o.status==='onTheWay'&&to==='completed'));
}
function cells(branch,table,start){
 check(Number.isSafeInteger(start)&&start%1800000===0,'Выберите получасовой интервал');
 return Array.from({length:4},(_,i)=>branch+'_'+table+'_'+(start+i*1800000));
}
module.exports={check,price,promo,rate,canMove,cells};
