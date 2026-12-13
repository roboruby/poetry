# Third-party notices - poetry-figma

The gem's own code is MIT, per LICENSE.txt. Its Figma plugin's panel
bundles ruby.wasm's JavaScript and loads ruby.wasm's build of Ruby, so that
Export selection runs Poetry's own ERB writer there.

## ruby.wasm, its JavaScript

- Source: https://github.com/ruby/ruby.wasm (MIT), the npm package `@ruby/wasm-wasi` 2.10.1
- Shipped, bundled: `plugin/dist/ui.html` carries the package's browser
  entry (`dist/browser`), which starts Ruby in the panel, with its
  dependencies `@bjorn3/browser_wasi_shim` 0.4.2 (MIT or Apache-2.0, the
  MIT terms taken) and `tslib` (0BSD)

```
MIT License

Copyright (c) 2022 Yuta Saito

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Ruby, compiled to WebAssembly

- Source: https://github.com/ruby/ruby.wasm (MIT), the npm package
  `@ruby/3.4-wasm-wasi` 2.10.1, its `dist/ruby.wasm` (Ruby 3.4.1, without
  the standard library)
- Not shipped: the panel downloads it from jsDelivr
  (`https://cdn.jsdelivr.net/npm/@ruby/3.4-wasm-wasi@2.10.1/dist/ruby.wasm`)
  the first time a selection is exported. Ruby is copyrighted free software
  by Yukihiro Matsumoto, under Ruby's license or the 2-clause BSD license;
  the package's `dist/NOTICE` lists the third-party material its builds may
  contain.

## Inter

- Source: https://github.com/rsms/inter (SIL Open Font License 1.1), release 3.19
- Not shipped: `Poetry::Figma::Fonts.install` downloads the release once
  into the capture's working folder, for Chrome to draw the components in
  the Inter Figma has.
