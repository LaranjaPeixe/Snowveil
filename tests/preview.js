// Loaded only in the standalone offline preview.
window.previewCommand = (() => {
  const s={enabled:1,active:1,auto:1,days:7,running:1,profile:'ads',allow:[],deny:[]};
  return (op, arg) => {
    if (op==='enable') s.active=s.enabled=arg;
    if (op==='profile') s.profile=arg;
    if (op==='interval') s.days=Number(arg);
    if (op==='auto') s.auto=arg;
    s.running=Number(s.active && s.auto);
    if (op==='allow'||op==='deny') s[op]=arg==='-'?[]:atob(arg).split('\n');
    const {domains,version,date}=demoRules[s.profile];
    if (op==='lookup') return s.allow.includes(arg)?'allow':s.deny.includes(arg)?'custom':domains.includes(arg)?'rule':'none';
    const matches=new Set([...domains,...s.deny]);
    for(const d of s.allow) matches.delete(d);
    return {...s,version,date,count:matches.size,hits:s.active?0:null};
  };
})();
