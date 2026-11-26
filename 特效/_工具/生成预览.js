#!/usr/bin/env node
// 给 特效/sheets 下的图集编号重命名，并生成 特效/特效预览.html
// 用法： node "特效/_工具/生成预览.js"
//
// 幂等：已经带 3 位编号前缀的文件不会再套一层。
// 会写 特效/编号对照表.csv 和 特效/sheets/index.json（更新 image 字段 + 加 num 字段）。

import { readFileSync, writeFileSync, renameSync, existsSync } from "node:fs";
import { join, dirname, basename } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, "..");                  // 特效/
const SHEETS = join(ROOT, "sheets");
const IDX_PATH = join(SHEETS, "index.json");

const pad3 = (n) => String(n).padStart(3, "0");
const NUM_RE = /^\d{3}_/;

const idx = JSON.parse(readFileSync(IDX_PATH, "utf8"));

// 全局编号：分类字典序 → 分类内名字字典序（id 本身就是 cat/name，直接排）
idx.sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));

const rows = [];
const data = [];
let renamed = 0, kept = 0, missing = 0;

for (let i = 0; i < idx.length; i++) {
  const e = idx[i];
  const n = i + 1;
  const [cat, nameSlug] = e.id.split("/");
  const dir = join(SHEETS, cat);
  const oldPng = join(dir, nameSlug + ".png");
  const oldJson = join(dir, nameSlug + ".json");

  const newBase = `${pad3(n)}_${nameSlug}`;
  const newPng = join(dir, newBase + ".png");
  const newJson = join(dir, newBase + ".json");

  // 幂等：目标已存在而源不存在 = 上一轮已经改过名，直接沿用
  if (!existsSync(oldPng) && existsSync(newPng)) {
    kept++;
  } else if (existsSync(oldPng)) {
    renameSync(oldPng, newPng);
    if (existsSync(oldJson)) renameSync(oldJson, newJson);
    renamed++;
  } else {
    console.error(`缺文件: ${oldPng}`);
    missing++;
    continue;
  }

  // 读 JSON 拿权威的帧数据
  const j = JSON.parse(readFileSync(newJson, "utf8"));
  const px = j.meta.pixelfx;
  const frames = j.frames.map((f) => [f.frame.x, f.frame.y, f.frame.w, f.frame.h, f.duration]);

  e.num = n;
  e.file = `${cat}/${newBase}.png`;
  e.image = `${cat}/${newBase}.png`;        // 保持原字段名，兼容旧脚本

  data.push({
    n,
    id: e.id,
    cat,
    name: e.name,
    file: "sheets/" + e.file,
    w: px.frameSize[0],
    h: px.frameSize[1],
    cols: px.columns,
    pivot: px.pivot,
    fps: px.fps,
    loop: !!px.loop,
    desc: e.desc,
    tags: e.tags,
    frames,
  });

  rows.push([pad3(n), cat, e.name, e.id, `${newBase}.png`, px.frameSize.join("x"), frames.length, px.loop ? "循环" : "一次性"]);
}

// index.json 回写
writeFileSync(IDX_PATH, JSON.stringify(idx, null, 1));

// 对照表（带 BOM，Excel 打开不乱码）
const csv = ["编号,分类,名称,原ID,文件名,帧尺寸,帧数,类型"]
  .concat(rows.map((r) => r.map((c) => (/[",]/.test(String(c)) ? `"${String(c).replace(/"/g, '""')}"` : c)).join(",")))
  .join("\r\n");
writeFileSync(join(ROOT, "编号对照表.csv"), "\uFEFF" + csv, "utf8");

// 生成 HTML
const tpl = readFileSync(join(HERE, "预览模板.html"), "utf8");
const html = tpl.replace("__DATA__", () => JSON.stringify(data));
writeFileSync(join(ROOT, "特效预览.html"), html, "utf8");

console.log(`重命名 ${renamed} 个，已编号跳过 ${kept} 个，缺失 ${missing} 个`);
console.log(`索引 ${data.length} 条 → 特效预览.html (${(html.length / 1024).toFixed(0)} KB)`);
console.log(`对照表 → 编号对照表.csv`);
