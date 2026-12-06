/* 李周安指南 · 离线/加速缓存
   第一次访问照常下载，之后所有图片直接走本地缓存，不再受 GitHub Pages 的 10 分钟限制。
   发版时把 VERSION 改一下，旧缓存会自动清掉。 */
var VERSION = "v2";
var CACHE = "hiand-guide-" + VERSION;

var CORE = ["./", "./index.html", "./og.jpg", "./profile.jpeg"];

self.addEventListener("install", function (e) {
    self.skipWaiting();
    e.waitUntil(
        caches.open(CACHE).then(function (c) {
            return Promise.all(CORE.map(function (u) {
                return c.add(u).catch(function () {});
            }));
        })
    );
});

self.addEventListener("activate", function (e) {
    e.waitUntil(
        caches.keys().then(function (keys) {
            return Promise.all(keys.map(function (k) {
                if (k !== CACHE) return caches.delete(k);
            }));
        }).then(function () { return self.clients.claim(); })
    );
});

function isImage(url) {
    return /\.(webp|jpe?g|png|gif|avif)(\?|$)/i.test(url.pathname);
}

self.addEventListener("fetch", function (e) {
    var req = e.request;
    if (req.method !== "GET") return;
    var url = new URL(req.url);
    if (url.origin !== self.location.origin) return;

    /* 视频/音频：完全交给浏览器原生处理，保留 Range 请求，才能边下边播 */
    if (/\.(mp4|webm|m4v|mov|mp3|m4a|ogg|wav)$/i.test(url.pathname)) return;

    /* 图片：缓存优先，没命中就下载并顺手存起来 */
    if (isImage(url)) {
        e.respondWith(
            caches.match(req).then(function (hit) {
                if (hit) return hit;
                return fetch(req).then(function (res) {
                    if (res && res.status === 200) {
                        var copy = res.clone();
                        caches.open(CACHE).then(function (c) { c.put(req, copy); });
                    }
                    return res;
                });
            })
        );
        return;
    }

    /* 其它（HTML/JS/CSS）：先走网络，失败再用缓存 */
    e.respondWith(
        fetch(req).then(function (res) {
            if (res && res.status === 200 && req.mode === "navigate") {
                var copy = res.clone();
                caches.open(CACHE).then(function (c) { c.put(req, copy); });
            }
            return res;
        }).catch(function () {
            return caches.match(req).then(function (hit) {
                return hit || caches.match("./index.html");
            });
        })
    );
});

/* 页面把「需要预存的图片清单」发过来，一次性存进缓存 */
self.addEventListener("message", function (e) {
    var data = e.data || {};
    if (data.type !== "precache" || !Array.isArray(data.urls)) return;
    e.waitUntil(
        caches.open(CACHE).then(function (c) {
            return Promise.all(data.urls.map(function (u) {
                return c.match(u).then(function (hit) {
                    return hit || c.add(u).catch(function () {});
                });
            }));
        })
    );
});
