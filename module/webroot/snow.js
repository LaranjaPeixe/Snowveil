'use strict';
// The decorative snow has no connection to the packet counter.
(() => {
  const canvas = document.getElementById('flakes');
  const main = canvas.parentElement;
  const toggle = document.getElementById('snowfall');
  const panel = document.getElementById('panel');
  const ctx = canvas.getContext('2d');
  if (!ctx) { toggle.hidden = true; return; }

  // Keep one bounded height profile per surface. Reuse it across rotations.
  const banks = [...main.querySelectorAll('#power,.linked-card,.divider')].map(node => {
    const thin = node.classList.contains('divider');
    return {node, thin, max:thin ? 4 : 7.5};
  });

  function deposit(bank, x, radius, strength) {
    const {depth, step, max} = bank;
    const start = Math.max(1, Math.ceil((x-radius)/step));
    const end = Math.min(depth.length-2, Math.floor((x+radius)/step));
    for (let i=start; i<=end; i++) {
      const d = (i*step-x)/radius;
      depth[i] += (max-depth[i]) * strength * (1-d*d);
    }
    bank.path = null;
  }

  function place(bank, rect) {
    const {node, thin} = bank;
    const box = node.getBoundingClientRect();
    const inset = thin ? 1 : parseFloat(getComputedStyle(node).borderTopLeftRadius);
    bank.x = box.left - rect.left + inset;
    bank.y = box.top - rect.top + .7;
    bank.width = box.width - 2*inset;
    const fresh = !bank.depth;
    if (fresh) bank.depth = new Float32Array(Math.ceil(bank.width / 2.5) + 1);
    bank.step = bank.width / (bank.depth.length - 1);
    bank.path = null;
    bank.fill = ctx.createLinearGradient(0, bank.y-bank.max, 0, bank.y);
    bank.fill.addColorStop(0,'#fff');
    bank.fill.addColorStop(.64,'#e8f6ff');
    bank.fill.addColorStop(1,'#a1c1e6');
    if (!fresh) return;
    // Start with scattered pockets of powder, leaving gaps along the edge.
    const n = Math.max(1,Math.round(bank.width/(thin ? 150 : 110)));
    for (let i=0; i<n; i++) {
      const x = bank.width*(.06+Math.random()*.88);
      const radius = (thin ? 6 : 10)*(.8+Math.random());
      deposit(bank, x, radius, .42+Math.random()*.39);
      for (let j=0; j<3; j++) {
        const offset = radius*(Math.random()-.5)*3;
        deposit(bank, x+offset, radius*(.35+Math.random()*.5), .15+Math.random()*.33);
      }
    }
  }

  function drawBank(bank, melt) {
    const {depth, x, y, step, thin} = bank;
    if (melt) {
      const loss = thin ? .05 : .12;
      for (let i=1; i<depth.length-1; i++) depth[i] = Math.max(0,depth[i]-loss);
      bank.path = null;
    }
    if (!bank.path) {
      const path = new Path2D();
      path.moveTo(x,y);
      for (let i=1; i<depth.length-1; i++) {
        path.quadraticCurveTo(x+i*step, y-depth[i],
          x+(i+.5)*step, y-(depth[i]+depth[i+1])/2);
      }
      path.lineTo(x+bank.width,y);
      path.closePath();
      bank.path = path;
    }
    ctx.globalAlpha = thin ? .66 : .94;
    ctx.fillStyle = bank.fill;
    ctx.fill(bank.path);
  }

  // Test the swept lower edge so that a fast flake cannot skip a thin line.
  function lands(x, from, to, size) {
    for (const bank of banks) {
      if (from >= bank.y || to < bank.y-bank.max) continue;
      const offset = x-bank.x;
      if (offset <= 0 || offset >= bank.width) continue;
      const surface = bank.y - bank.depth[Math.round(offset/bank.step)];
      if (from < surface && to >= surface && Math.random() < (bank.thin ? .22 : .32)) {
        const radius = (bank.thin ? 4 : 6) + size*1.6;
        deposit(bank, offset, radius, .29+Math.random()*.35);
        return true;
      }
    }
    return false;
  }

  let w, h, horizon, quiet = [], time = 0;
  const flakes = [];
  function layout() {
    const rect = main.getBoundingClientRect();
    w = rect.width; h = rect.height;
    const scale = Math.min(devicePixelRatio || 1,1.5);
    canvas.width = Math.round(w*scale);
    canvas.height = Math.round(h*scale);
    ctx.setTransform(scale,0,0,scale,0,0);
    ctx.lineCap = 'round';
    ctx.strokeStyle = '#fff';
    for (const bank of banks) place(bank,rect);
    horizon = document.getElementById('rulesCard').getBoundingClientRect().top-rect.top;

    // Cache the quiet areas around text and switches, never measure in draw().
    quiet = [];
    for (const el of main.querySelectorAll('.brand,#snowfall,#power,#flakeStats,.subscription>*,.row')) {
      const r = el.getBoundingClientRect();
      const x = r.left-rect.left, y = r.top-rect.top;
      if (el.classList.contains('row')) {
        const cy = y+r.height/2;
        quiet.push([x+10,cy-17,x+r.width*(el.id==='push' ? .56 : .43),cy+17],
                   [x+r.width*.76,cy-17,x+r.width-10,cy+17]);
      } else if (r.width) quiet.push([x,y,x+r.width,y+r.height]);
    }
    const count = Math.min(150,Math.ceil(w*h/3150));
    flakes.length = Math.min(flakes.length,count);
    while (flakes.length<count) {
      const depth = Math.random();
      flakes.push({x:Math.random(), y:Math.random(), speed:16+depth*31, foreground:depth>.75,
        size:flakes.length%10 ? .55+depth*1.25 : 2.8+depth*2.1,
        phase:Math.random()*Math.PI*2, alpha:.48+Math.random()*.48});
    }
  }

  let frame, tick, last = 0;
  function draw(now) {
    const dt = Math.max(0, Math.min(.1,(now-last)/1000));
    last = now;
    const melt = Math.floor(time+dt) !== Math.floor(time);
    time += dt;
    ctx.clearRect(0,0,w,h);
    ctx.fillStyle = '#fff';
    const wind = 8*Math.sin(time*.38);
    for (const f of flakes) {
      const y = f.y*h, next = y + dt*f.speed;
      const x = f.x*w + wind + 10*Math.sin(time*.85+f.phase);
      // Near flakes pass in front of the edges all the way down the page.
      if (next>h || (!f.foreground && lands(x,y+f.size,next+f.size,f.size))) {
        f.x = Math.random(); f.y = -f.size/h;
        continue;
      }
      f.y = next/h;
      const muted = quiet.some(r => x>r[0] && next>r[1] && x<r[2] && next<r[3]);
      ctx.globalAlpha = f.alpha * (muted ? .09 : next<horizon ? 1 : .62) * Math.min(1,(h-next)/36);
      ctx.beginPath();
      if (f.size<2) {
        ctx.arc(x,next,f.size,0,2*Math.PI);
        ctx.fill();
      } else {
        for (let i=0; i<3; i++) {
          const angle = i*Math.PI/3 + time*.33 + f.phase;
          const dx = Math.cos(angle)*f.size, dy = Math.sin(angle)*f.size;
          ctx.moveTo(x-dx,next-dy); ctx.lineTo(x+dx,next+dy);
        }
        ctx.stroke();
      }
    }
    for (const bank of banks) drawBank(bank,melt);
    tick = setTimeout(() => { frame = requestAnimationFrame(draw); },45);
  }

  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  let setting, visible = true;
  try { setting = localStorage.getItem('snow'); } catch {}
  function stop() {
    clearTimeout(tick);
    cancelAnimationFrame(frame);
  }
  function refresh() {
    stop();
    const enabled = setting ? setting==='on' : !motion.matches;
    toggle.setAttribute('aria-pressed',String(enabled));
    canvas.hidden = !enabled;
    if (!enabled || document.hidden || panel.open || !visible) return;
    layout();
    last = performance.now();
    draw(last);
  }
  toggle.onclick = () => {
    setting = canvas.hidden ? 'on' : 'off';
    try { localStorage.setItem('snow',setting); } catch {}
    refresh();
  };
  new MutationObserver(refresh).observe(panel,{attributes:true,attributeFilter:['open']});
  if ('ResizeObserver' in window) {
    const observer = new ResizeObserver(refresh);
    for (const el of main.querySelectorAll('header,#power,#flakeStats,section,.row')) observer.observe(el);
    observer.observe(main);
  }
  if ('IntersectionObserver' in window) new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    refresh();
  }).observe(main);
  motion.addEventListener('change',refresh);
  window.addEventListener('resize',refresh);
  window.addEventListener('pagehide',stop);
  window.addEventListener('pageshow',refresh);
  document.addEventListener('visibilitychange',refresh);
  refresh();
})();
