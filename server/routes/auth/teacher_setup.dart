import 'dart:convert';
import 'dart:math';
import 'package:dart_frog/dart_frog.dart';
import 'package:server/auth/teacher_setup.dart';

Future<Response> onRequest(RequestContext context) async {
  final request = context.request;
  const headers = {
    'Cache-Control': 'no-store',
    'Referrer-Policy': 'no-referrer',
    'X-Content-Type-Options': 'nosniff',
  };
  if (request.method == HttpMethod.get) {
    final rng = Random.secure();
    final nonce = base64.encode(List.generate(18, (_) => rng.nextInt(256)));
    return Response(
      headers: {
        ...headers,
        'Content-Type': 'text/html; charset=utf-8',
        'Content-Security-Policy':
            "default-src 'none'; style-src 'nonce-$nonce'; "
            "script-src 'nonce-$nonce'; connect-src 'self'; frame-ancestors 'none'; "
            "base-uri 'none'; form-action 'none'",
      },
      body: _page.replaceAll('NONCE_HERE', nonce),
    );
  }
  if (request.method != HttpMethod.post) return Response(statusCode: 405);
  try {
    final text = await request.body();
    if (text.length > 2048) return Response(statusCode: 413);
    final body = jsonDecode(text);
    if (body is! Map ||
        body['secret'] is! String ||
        body['password'] is! String) {
      return Response(statusCode: 400);
    }
    final ok = await TeacherSetup.complete(
      body['secret'] as String,
      body['password'] as String,
    );
    return Response.json(
      statusCode: ok ? 200 : 400,
      headers: headers,
      body: {'ok': ok},
    );
  } on FormatException {
    return Response(statusCode: 400);
  } catch (_) {
    return Response(statusCode: 503);
  }
}

const _page = r'''
<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>CheckMate | Teacher access</title>
<style nonce="NONCE_HERE">
*{box-sizing:border-box}body{margin:0;background:#f8fafc;color:#111c33;font:16px/1.5 system-ui}
main{margin:8vh auto;padding:28px;width:min(94%,450px);background:white;border:1px solid #e2e8f0;border-radius:22px}
h1{font-size:24px}b{font-size:14px}label{font-weight:600}input,button{display:block;width:100%;font:inherit;padding:12px;border:1px solid #64748b;border-radius:14px;margin:6px 0 18px}
button{background:#111c33;color:white;cursor:pointer}button:disabled{opacity:.6}
@media(prefers-color-scheme:dark){body,input{background:#0b1120;color:#f8fafc}main{background:#111a2e;border-color:#334155}}
</style><main><b>CheckMate · Teacher Portal</b><h1>Set your CheckMate password</h1>
<p id="status" role="status">Choose a unique password of 8 to 128 characters. Keep your Outlook password separate.</p>
<form method="post" hidden><label>New password<input type="password" autocomplete="new-password" required minlength="8" maxlength="128"></label>
<label>Confirm password<input type="password" autocomplete="new-password" required maxlength="128"></label>
<button>Save password</button></form><noscript>Enable JavaScript to use your setup link.</noscript></main>
<script nonce="NONCE_HERE">
const secret=location.hash.slice(1), form=document.querySelector('form'), msg=document.querySelector('#status');
history.replaceState(null,'',location.pathname);
if(/^[A-Za-z0-9_-]{43}$/.test(secret)) form.hidden=false;
else msg.textContent='Open the full link from your STI email.';
form.onsubmit=async e=>{
 e.preventDefault();
 const [a,b,btn]=form.elements;
 if(a.value!==b.value || a.value.trim().length<8){msg.textContent='Enter matching passwords with at least 8 characters.';return}
 btn.disabled=true;
 try{
 const res=await fetch(location.pathname,{method:'POST',credentials:'omit',redirect:'error',headers:{'Content-Type':'application/json'},body:JSON.stringify({secret,password:a.value})});
 if(res.ok && (await res.json()).ok===true){
 form.reset();form.hidden=true;msg.textContent='Password saved. Return to CheckMate and sign in with your STI email.';}
 else msg.textContent='Choose a different password or ask your administrator for a new link if this one expired.';
 }catch{msg.textContent='Connection interrupted. Try signing in before retrying.'}
 finally{btn.disabled=false}
};
</script></html>''';
