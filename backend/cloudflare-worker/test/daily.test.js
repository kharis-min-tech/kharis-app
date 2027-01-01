import {test} from 'node:test';
import assert from 'node:assert/strict';
import {dailyCalendar} from '../src/daily.js';

test('stable calendar, playable archive, no recent repeats across imports', () => {
  const rows = Array.from({length:151},(_,i)=>({id:String(i+1),title:'Message',date_preached:i?'2025-01-01':'2026-12-29',audio_url:'https://example.org/audio'}));
  rows.push({...rows[2],id:'bad',audio_url:''});
  let picks={};
  for(let i=0;i<100;i++){
    const now=new Date(Date.UTC(2026,11,30+i));
    const next=dailyCalendar(rows,picks,now);
    const day=now.toISOString().slice(0,10);
    if(i)assert.equal(next[day],picks[day]);
    picks=next;
    const recent=Object.values(picks).slice(-91);
    assert.equal(new Set(recent).size,recent.length);
    assert(!recent.includes('bad') && !recent.includes('1'));
  }
  assert.deepEqual(dailyCalendar([rows[0]]),{});
});
