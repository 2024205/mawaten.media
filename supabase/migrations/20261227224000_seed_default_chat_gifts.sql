insert into public.chat_gifts(name, emoji, coin_cost, sort_order)
select seed.name, seed.emoji, seed.coin_cost, seed.sort_order
from (values
  ('وردة','🌹',10::bigint,10),
  ('قلب','❤️',25::bigint,20),
  ('نجمة','⭐',50::bigint,30),
  ('تاج','👑',150::bigint,40),
  ('سيارة فاخرة','🚘',500::bigint,50),
  ('قلعة','🏰',1000::bigint,60)
) as seed(name,emoji,coin_cost,sort_order)
where not exists (
  select 1 from public.chat_gifts g where g.name=seed.name
);