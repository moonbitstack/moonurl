// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

// Compact representative subset of the Mozilla Public Suffix List
// covering ICANN gTLDs/ccTLDs (including multi-label, wildcard, and exception
// rules) and major Private hosting suffixes.

///|
let icann_rules : Array[String] = [
  "ac", "ac.jp", "ac.uk", "ae", "aero", "af", "ag", "ai", "al", "am", "app", "ar",
  "arpa", "as", "asia", "at", "au", "biz", "br", "ca", "cat", "ch", "cn", "co", "co.id",
  "co.il", "co.in", "co.jp", "co.kr", "co.nz", "co.uk", "co.za", "com", "com.au",
  "com.br", "com.cn", "com.hk", "com.mx", "com.sg", "com.tw", "coop", "cz", "de",
  "dev", "dk", "edu", "edu.au", "edu.cn", "edu.uk", "ee", "es", "eu", "fi", "fr",
  "gov", "gov.au", "gov.cn", "gov.uk", "gr", "hk", "hu", "id", "ie", "il", "in",
  "info", "int", "io", "ir", "is", "it", "jp", "kr", "kz", "lt", "lu", "lv", "me",
  "mil", "mobi", "mx", "my", "name", "net", "net.au", "net.cn", "net.uk", "nl", "no",
  "nz", "org", "org.au", "org.cn", "org.uk", "pl", "pro", "pt", "ro", "ru", "se",
  "sg", "si", "sk", "tel", "th", "tr", "tv", "tw", "ua", "uk", "us", "vn", "xxx",
  "za", "ck", "*.ck", "!www.ck", "*.bd", "*.cy", "*.er", "*.fk", "*.gu", "*.jm",
  "*.kh", "*.mm", "*.np", "*.pg", "*.ye", "*.zw", "kobe.jp", "*.kobe.jp", "!city.kobe.jp",
  "kawasaki.jp", "*.kawasaki.jp", "!city.kawasaki.jp", "xn--p1ai", "xn--fiqs8s",
  "xn--node",
]

///|
let private_rules : Array[String] = [
  "github.io", "gitlab.io", "githubusercontent.com", "herokuapp.com", "netlify.app",
  "pages.dev", "vercel.app", "workers.dev", "fly.dev", "onrender.com", "appspot.com",
  "cloudfront.net", "amazonaws.com", "s3.amazonaws.com", "azurewebsites.net", "blob.core.windows.net",
  "web.app", "firebaseapp.com", "blogspot.com", "wordpress.com", "myshopify.com",
  "ngrok.io",
]
