"""Builds the ClearSMS website into site/. base.css and menu.js are shared with the other Dhiva Labs app sites."""
import os
W=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','site','')
MAIL='<a href="mailto:reachout@dhivalabs.com">reachout@dhivalabs.com</a>'
GH='https://github.com/Dhiva-Labs/ClearSMS'
import hashlib
V=hashlib.sha256(b''.join(open(W+'assets/'+f,'rb').read() for f in('base.css','site.css','menu.js','site.js'))).hexdigest()[:8]
def page(path,title,desc,head,body,cur='',js=False):
    n=lambda href,t:f'<a href="{href}"{" aria-current=\"page\"" if href==cur else ""}>{t}</a>'
    h=f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
<meta name="description" content="{desc}">
<link rel="canonical" href="https://clearsms.dhivalabs.com{path}">
<meta name="theme-color" content="#e3e8ff">
<meta property="og:type" content="website">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{desc}">
<meta property="og:url" content="https://clearsms.dhivalabs.com{path}">
<meta property="og:image" content="https://clearsms.dhivalabs.com/assets/social.png">
<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="apple-touch-icon" href="/assets/icon-192.png">
<link rel="stylesheet" href="/assets/base.css?v={V}">
<link rel="stylesheet" href="/assets/site.css?v={V}">
<script src="/assets/menu.js?v={V}" defer></script>{f'<script src="/assets/site.js?v={V}" defer></script>' if js else ''}
</head>
<body class="{'home' if js else 'sub'}">
<a class="skip" href="#main">Skip to content</a>
<header class="site"><div class="wrap bar"><a class="mark" href="/"><img src="/assets/icon-192.png" width="36" height="36" alt="">ClearSMS</a><button type="button" class="menu" aria-expanded="false" aria-controls="nav" hidden>Menu</button><nav id="nav" aria-label="Main">{n('/data/','Your data')}{n('/privacy/','Privacy policy')}<a class="btn" href="/#test">Join the test</a></nav></div></header>
<main id="main">
<div class="top"><div class="wrap">{head}</div></div>
{body}
</main>
<footer><div class="wrap"><p>ClearSMS is made by <a href="https://dhivalabs.com">Dhiva Labs</a></p><nav aria-label="More"><a href="/data/">Your data</a><a href="/privacy/">Privacy policy</a><a href="{GH}">Source code</a><a href="mailto:reachout@dhivalabs.com">Contact</a></nav></div></footer>
</body>
</html>
'''
    f=W+path.strip('/') if path.endswith('.html') else os.path.join(W+path.strip('/'),'index.html'); os.makedirs(os.path.dirname(f),exist_ok=True); open(f,'w').write(h)

IC={'personal':'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm0 2c-3 0-8 1.500-8 4.500V20h16v-1.500c0-3-5-4.500-8-4.500Z',
'money':'M12 2 3 7v2h18V7L12 2ZM5 11v6h3v-6H5Zm5.500 0v6h3v-6h-3Zm5.500 0v6h3v-6h-3ZM3 19v2.500h18V19H3Z',
'orders':'M3 5a1 1 0 0 0-1 1v11h2a3 3 0 0 0 6 0h4a3 3 0 0 0 6 0h2v-5l-3-4h-3V5H3Zm4 10.500a1.500 1.500 0 1 1 0 3 1.500 1.500 0 0 1 0-3Zm10 0a1.500 1.500 0 1 1 0 3 1.500 1.500 0 0 1 0-3ZM16 9.500h2.500L20.500 12H16V9.500Z',
'otp':'M7 7a5 5 0 1 0 4.600 7H15v3h4v-3h2v-4h-9.400A5 5 0 0 0 7 7Zm0 3a2 2 0 1 1 0 4 2 2 0 0 1 0-4Z',
'promo':'M3 10v4a1 1 0 0 0 1 1h2l1 5h3l-1-5h1l7 4V5l-7 4H4a1 1 0 0 0-1 1Zm16-1.500v7a4 4 0 0 0 0-7Z'}
M=[('personal','Personal','Asha','Lunch on Saturday? The new place is open'),
('money','Transactions','VM-MYBANK-S','Rs 1,250.00 debited from A/c XX4321'),
('promo','Promotions','AD-SHOPNOW-P','Weekend sale: 40% off shoes'),
('orders','Orders','AD-GROCER-S','Order #48213 is out for delivery'),
('otp','OTP','JD-SIGNIN-S','482 913 is your code to sign in'),
('personal','Personal','Ravi','Reached home. Thanks for today!')]
li='\n'.join(f'<li class="{c}"><span class="ic"><svg viewBox="0 0 24 24" aria-hidden="true"><path fill-rule="evenodd" d="{IC[c]}"/></svg></span><b>{s}<em>{l}</em></b><span class="t">{t}</span></li>' for c,l,s,t in M)
tabs=''.join(f'<button type="button" data-type="{k}" aria-pressed="{"true" if k=="all" else "false"}">{t}</button>' for k,t in [('all','All'),('personal','Personal'),('money','Transactions'),('orders','Orders'),('otp','OTP'),('promo','Promotions')])
hero=f'''<div class="hero grid"><div class="l"><h1>Your texts, sorted on your phone</h1>
<p class="lead">ClearSMS is a free Android SMS app that puts people, bank alerts, deliveries, codes and offers in their own tabs. It has no internet access, so your messages can’t be sent to us.</p>
<div class="actions"><a class="btn" href="#test">Join the test</a><a class="quiet" href="/data/">How it treats your data</a></div></div>
<div class="r show"><div class="sorter sheet"><h2>Messages</h2><div class="tabs" role="group" aria-label="Show messages of one type" hidden>{tabs}</div>
<ul class="msgs">
{li}
</ul></div></div>
</div>'''
S=[('inbox','A calmer inbox','People, money, orders and codes each get a tab. Offers arrive silently.','ClearSMS inbox with a personal message, a bank alert, a delivery and a code'),
('codes','Codes in one tap','Copy a verification code from the message or straight from its notification.','A sign-in code with a Copy button under it'),
('sim','The right SIM','See which SIM each text used, and choose the one that sends your reply.','A chat with a Send with SIM 1 menu above the text box'),
('scam','Scam warnings','Turn on warnings for risky links and fake bank messages. They can miss some.','A fake bank message marked as a possible scam')]
figs='\n'.join(f'<li><figure><img class="{f}" src="/assets/{f}.webp" width="588" height="972" alt="{a}" loading="lazy"><figcaption><h3>{t}</h3><p>{d}</p></figcaption></figure></li>' for f,t,d,a in S)
def cols(rows): return '<dl class="cols three">'+''.join(f'<div><dt>{a}</dt><dd>{b}</dd></div>' for a,b in rows)+'</dl>'
home=f'''<section aria-labelledby="look"><div class="wrap grid"><div class="say"><h2 id="look">Built around the texts you get</h2><p>These are the app’s real screens, with made-up messages.</p></div>
<ul class="shots under" tabindex="0" role="list" aria-label="Screenshots">
{figs}
</ul></div></section>
<section class="deep" aria-labelledby="priv"><div class="wrap grid">
<div class="say l"><h2 id="priv">It can’t send your messages to us</h2><p>Android only lets an app go online if it asks for internet permission. ClearSMS doesn’t ask. Sorting, search and scam checks all run on your phone.</p><p>There are no ads, no accounts and no analytics.</p><p class="more"><a href="/data/">Everything ClearSMS uses and stores</a></p></div>
<dl class="facts two r">
<div><dt>SMS</dt><dd>To receive, show, sort and send your texts, only while ClearSMS is your default SMS app.</dd></div>
<div><dt>Contacts</dt><dd>To show names and pictures instead of numbers.</dd></div>
<div><dt>Phone</dt><dd>To list your SIMs so you can choose one. It doesn’t make calls or read your call history.</dd></div>
<div><dt>Notifications</dt><dd>To tell you about new messages.</dd></div>
</dl></div></section>
<section id="test" class="tint" aria-labelledby="join"><div class="wrap grid">
<div class="say l"><h2 id="join">Help test ClearSMS</h2></div><div class="say r"><p>ClearSMS is in closed testing on Google Play. Google asks for at least 12 testers for 14 days before an app like this can be released to everyone, so staying in the test really helps.</p></div>
<ol class="cols three steps">
<li><h3>Join the testers’ group</h3><p>Open the group and choose Join group.</p><a class="btn" href="https://groups.google.com/g/clearsms-testers">Open the group</a></li>
<li><h3>Become a tester</h3><p>This page shows an error if you haven’t joined the group first.</p><a class="btn" href="https://play.google.com/apps/testing/com.dhivalabs.clear_sms">Open the test page</a></li>
<li><h3>Install and set as default</h3><p>Install ClearSMS from Google Play, then set it as your default SMS app when it asks. You can switch back at any time.</p></li>
</ol><p class="cap more">You need Android 8 or later. Use the same Google account for every step.</p></div></section>
<section aria-labelledby="know"><div class="wrap"><div class="say"><h2 id="know">Good to know first</h2></div>'''+cols([
('Picture messages and RCS','ClearSMS handles text messages. It doesn’t send or receive MMS or RCS chats, and RCS pauses while it is your default SMS app.'),
('Your messages stay yours','They live in Android’s own message store, so they’re still there if you switch apps or uninstall.'),
('Found a problem?',f'Write to {MAIL} or <a href="{GH}/issues">report it on GitHub</a>. Please leave out private messages and codes.')])+'</div></section>'
page('/','ClearSMS: a private SMS app that sorts your texts','A free Android SMS app that sorts your texts on your phone, with no internet access, ads or accounts.',hero,home,js=True)

data=f'''<div class="wrap doc"><div class="text">
<h2>What we collect</h2>
<p>Nothing. ClearSMS has no internet permission, no account, no ads and no analytics, so no data about you or your messages reaches Dhiva Labs. We share and sell nothing, because we have nothing. Our Data safety answers on Google Play say the same.</p>
<h2>What the app uses on your phone</h2>
<div class="scroll" tabindex="0" role="region" aria-label="What the app uses"><table><thead><tr><th scope="col">Access</th><th scope="col">What it is for</th><th scope="col">Leaves your phone?</th></tr></thead><tbody>
<tr><th scope="row">SMS</th><td>Receive, show, sort, send and delete texts. Used only while ClearSMS is your default SMS app.</td><td>Only a text you send, through your mobile operator</td></tr>
<tr><th scope="row">Contacts</th><td>Show names and pictures, and help you pick who to write to.</td><td>No</td></tr>
<tr><th scope="row">Phone</th><td>List your SIMs so you can choose one. It doesn’t make calls or read your call history.</td><td>No</td></tr>
<tr><th scope="row">Notifications and vibration</th><td>Alert you to new messages.</td><td>No</td></tr>
<tr><th scope="row">Fingerprint, face or screen lock</th><td>Only for the optional app lock. Android does the check and tells ClearSMS whether it matched.</td><td>No</td></tr>
</tbody></table></div>
<p>Android also requires a default SMS app to declare that it can receive picture messages. ClearSMS declares this, but it doesn’t download or send them.</p>
<h2>What is stored, and where</h2>
<ul><li><strong>Messages</strong> stay in Android’s own message store. Other apps you have given SMS access can read them there too.</li>
<li><strong>Settings</strong> are kept in ClearSMS’s private storage. They aren’t included in backups.</li></ul>
<h2>When something leaves the app</h2>
<p>Only when you do it: you send a text, open a link, or share, forward or copy something. A link or shared item opens in the app you choose, and that app’s own privacy policy applies.</p>
<h2>How to delete your data</h2>
<ul><li><strong>Messages:</strong> delete single messages or whole chats in the app.</li>
<li><strong>Old codes and offers:</strong> turn on automatic deletion in Settings. It is off at first.</li>
<li><strong>Settings:</strong> uninstall ClearSMS. Your messages stay on the phone.</li></ul>
<p>There is nothing to ask us to delete, because we hold no data from the app. If you email us, we keep your message only to answer it, and you can ask us to delete it.</p>
<h2>Check it yourself</h2>
<p>ClearSMS’s <a href="{GH}">source code</a> is public. The permissions it asks for are listed in <a href="{GH}/blob/main/android/app/src/main/AndroidManifest.xml">its manifest file</a>, and internet isn’t one of them.</p>
<h2>Questions</h2><p>Write to {MAIL}. The full <a href="/privacy/">privacy policy</a> is on its own page.</p>
</div></div>'''
page('/data/','Your data in ClearSMS','What ClearSMS uses on your phone, what it stores, and why no data is collected.','<div class="dochead"><h1>Your data in ClearSMS</h1><p class="lead">ClearSMS collects nothing. Here is each thing it uses on your phone, and why.</p></div>',data,'/data/')

pol=f'''<div class="wrap doc"><div class="text">
<p>Last updated: 23 December 2026</p>
<p>This policy covers the Android app ClearSMS (com.dhivalabs.clear_sms), made by Dhiva Labs, and this website.</p>
<h2>Summary</h2><p>ClearSMS works entirely on your phone. It has no internet permission, so it cannot send your messages, contacts or any other data to Dhiva Labs or anyone else. There are no ads, analytics or accounts.</p>
<h2>What the app uses</h2><ul>
<li><strong>SMS:</strong> to show, receive, send, sort and delete your text messages, and to warn you about possible scams if you turn that on.</li>
<li><strong>Contacts:</strong> to show names and pictures instead of numbers and to let you pick who to write to.</li>
<li><strong>Phone:</strong> to list the SIMs in your phone, so you can choose which one sends a text. ClearSMS does not make calls or read your call history.</li>
<li><strong>Notifications:</strong> to alert you to new messages.</li>
<li><strong>App lock (optional):</strong> Android checks your fingerprint, face or screen lock and only tells ClearSMS whether it matched.</li></ul>
<p>SMS access is used only while ClearSMS is your default SMS app.</p>
<h2>Sharing</h2><p>Dhiva Labs collects nothing from the app and shares nothing. Information leaves the app only when you choose: a text you send goes through your mobile operator, like any SMS, and a link, picture, contact or shared message opens in the app you pick for it.</p>
<h2>Where data is stored</h2><p>Messages stay in the standard Android message store on your phone, which other apps you have given SMS access can also read. ClearSMS stores only your settings itself, in its private storage, and they are not included in backups.</p>
<h2>Deleting data</h2><p>You can delete messages and conversations in the app. Old promotions and verification codes are deleted automatically only if you turn that on in Settings. Uninstalling ClearSMS removes its settings; your messages remain on the phone.</p>
<h2>Children</h2><p>ClearSMS is a general-purpose messaging app and is not directed at children. It collects no data from anyone.</p>
<h2>This website</h2><p>These pages set no cookies and use no analytics or outside scripts. Our hosting provider, Hostinger, may keep ordinary server logs, such as IP addresses and pages requested, to run and protect the service. If you email us, we use your message only to answer you.</p>
<h2>Changes</h2><p>If this policy changes, the new version is published at this address with a new date.</p>
<h2>Contact</h2><p>Dhiva Labs, <a href="https://dhivalabs.com">dhivalabs.com</a>. Email {MAIL}, or use <a href="{GH}/issues">GitHub issues</a> for questions that can be public.</p>
</div></div>'''
page('/privacy/','ClearSMS privacy policy','The privacy policy for the ClearSMS Android app by Dhiva Labs.','<div class="dochead"><h1>Privacy policy</h1><p class="lead">The short version: ClearSMS has no internet access, so your messages stay with you.</p></div>',pol,'/privacy/')
page('/404.html','Page not found: ClearSMS','This page does not exist.','<div class="dochead"><h1>This page doesn’t exist</h1><p class="lead">The address may be old or mistyped.</p></div>','<div class="wrap doc"><p><a class="btn" href="/">Go to the ClearSMS home page</a></p></div>')
open(W+'robots.txt','w').write('User-agent: *\nAllow: /\nSitemap: https://clearsms.dhivalabs.com/sitemap.xml\n')
open(W+'sitemap.xml','w').write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'+''.join(f'<url><loc>https://clearsms.dhivalabs.com{p}</loc></url>' for p in ['/','/data/','/privacy/'])+'</urlset>\n')
open(W+'.htaccess','w').write('''RewriteEngine On
RewriteCond %{HTTPS} !=on
RewriteCond %{HTTP:X-Forwarded-Proto} !=https
RewriteRule ^(.*)$ https://%{HTTP_HOST}/$1 [R=301,L]
ErrorDocument 404 /404.html
Options -Indexes
AddType font/woff2 .woff2
AddType image/webp .webp
<IfModule mod_expires.c>
  ExpiresActive On
  ExpiresByType text/html "access plus 0 seconds"
  ExpiresByType text/css "access plus 1 hour"
  ExpiresByType application/javascript "access plus 1 hour"
  ExpiresByType image/webp "access plus 1 month"
  ExpiresByType font/woff2 "access plus 1 year"
</IfModule>
<IfModule mod_headers.c>
  Header always set X-Content-Type-Options "nosniff"
  Header always set Referrer-Policy "strict-origin-when-cross-origin"
  Header always set Content-Security-Policy "default-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
  Header always set Permissions-Policy "geolocation=(), microphone=(), camera=()"
</IfModule>
''')
