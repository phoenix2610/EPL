<div align="center">
  <img src="documentation/EPL_logo.png" alt="EPL Logo" width="200"/>
  <h1>EPL — English Programming Language</h1>
  <p><em>"Your thoughts are the syntax."</em></p>

  [![Version](https://img.shields.io/badge/version-1.12-blue.svg)](documentation/EPL_v1.12_Release.md)
  [![CI](https://github.com/phoenix2610/EPL/actions/workflows/ci.yml/badge.svg)](https://github.com/phoenix2610/EPL/actions/workflows/ci.yml)
  [![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
  [![Language](https://img.shields.io/badge/language-C11-orange.svg)](#)
  [![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20Arch-informational.svg)](#)
  
  <p>
    A programming language written in plain English, built so a <b>small AI model running on your own computer</b> <br />
    can write and maintain a small business's software. Your data never has to leave the building, <br />
    and the program can only touch what you allow.
  </p>
</div>

---

## 📖 Table of Contents
- [Who EPL is for](#-who-epl-is-for)
- [Philosophy & The "Vibe Coder" Problem](#-philosophy--the-vibe-coder-problem)
- [Quick Start](#-quick-start)
- [Interactive Syntax Guide](#-interactive-syntax-guide)
- [The Full Stack Vision](#-the-full-stack-vision)

---

## 🏪 Who EPL is for

A shop, clinic or workshop wants software for its stock, invoices and
bookings. Sending its customer data to a cloud AI is a privacy risk, and
letting an AI write code that can do anything on the office PC is a security
risk. EPL addresses both:

- **A small local model can write it.** The whole language fits in one
  ~4k-token file ([`llms.txt`](llms.txt)). The syntax is English, and errors
  tell the model exactly what to write instead. It runs on the operator's
  machine with tools like Ollama, so no data goes to the cloud.
- **The operator decides what the program may touch.** By default a program
  sees only its own folder. Shell commands, the network, other files and
  secrets each need one plain-English line in `permissions.txt`, a file the
  program can never write. See
  [documentation/Permissions.md](documentation/Permissions.md).
- **The program stays readable.** The operator can read what the model wrote,
  because it's English.
- **It runs on modest hardware.** One small C binary with no dependencies,
  about 2–3 MB of RAM while running.

---

## 🧠 Philosophy & The "Vibe Coder" Problem

EPL exists to solve the modern **vibe coder problem**.
When developers use AI to generate all their code, they lose their mental model of the system. In EPL, your thought process *is* the source code.

```text
Human thought → EPL → C Interpreter → Execution
                ↑
         You always stay here.
```

### Why EPL?
EPL is designed to be written and read by LLMs. That is a measurable claim, so we measure it: [`eval/`](eval/) gives a model the one-file spec ([`llms.txt`](llms.txt)) and a set of programming tasks, and scores how often its EPL runs correctly on the first try — next to the same model writing Python.
With features like **`.EPD` (Semantic Indexes)**, the **3D Frontend Engine**, and the **v1.8 System Runtime**, LLMs can orchestrate entire AI pipelines — writing service logic, file I/O, and socket IPC — all in plain English.
**v1.9** makes that output trustworthy: named parameters, errors that surface instead of vanishing, and a real JSON type.

### Built for models to write

- **[`llms.txt`](llms.txt)**: the whole language in one file, small enough to
  put in a prompt. Every example in it runs in CI, so the spec can't drift
  from the interpreter.
- **`epl --check file.EP`**: a parse-only validity check (exit 0/1), for
  generate → check → fix loops.
- **Errors that say what to write.** `unknown name 'totl' — did you mean
  'total'?` and `EPL has no 'sort'; write: sorted LIST`, instead of silently
  running on with `null`.
- **[`eval/`](eval/)**: an eval that scores a model writing EPL against the
  same model writing Python, first try and after one repair turn.
- **The operator, not the model, decides what a program may touch.** With no
  setup, a program can only read and write its own folder: no shell, network,
  environment variables or files elsewhere. Anything more is one line in
  `permissions.txt`, a file programs can never write. See
  [documentation/Permissions.md](documentation/Permissions.md).

<details>
<summary><strong>🔍 Click to see how Semantic Indexing (.EPD) works</strong></summary>

Instead of parsing thousands of lines of logic, the EPL compiler generates `.EPD` index files. 
An LLM navigating a 10,000-line codebase reads the 800-token `.EPD` file, finds the exact function, and only reads what it needs to modify.

**Generation:**
```bash
./epl --describe program.EP      # Generates program.EPD
```
</details>

---

## 🚀 Quick Start

### Build from Source
EPL is incredibly fast and has zero external dependencies outside of standard C.
```bash
# Arch Linux / any POSIX system (needs gcc, make, python3)
cd build
make
```

### Run the test suite
```bash
cd build && make test
```

### Run a File
```bash
./epl program.EP           # Logic execution
./epl --check program.EP   # Syntax check only (exit 0 if valid)
./epl dashboard.EPF        # Generates Live HTML Dashboards
```

### Launch the REPL
```bash
./epl
```

---

## ⚡ Interactive Syntax Guide

*Click on any section below to expand and explore the EPL syntax!*

<details>
<summary><strong>📦 Variables & Smart Collections</strong></summary>

EPL uses `set` for initialization and `update` for mutation.
```epl
set name as "Phoenix"
set scores as [85, 92, 78, 95]

update name as "Tathya"
```

EPL supports advanced, readable filtering natively:
```epl
set passed as scores where score at least 60
show average of passed
show "Highest: " + maximum of scores
```
</details>

<details>
<summary><strong>🔀 Conditionals & Loops</strong></summary>

Clean and readable control flow:
```epl
if score at least 60 then
    show "Passed"
otherwise if score at least 50 then
    show "Make-up Exam"
otherwise
    show "Fail"
!
```

```epl
for each student in students
    show student
!

repeat 5 times with i        # i counts 0,1,2,3,4 — matches `item i of list`
    show "Step " + i
!
```
</details>

<details>
<summary><strong>⚙️ Activities (Functions) & Error Handling</strong></summary>

Functions are defined as "activities". They map to human tasks.
Parameters are named with `taking`, and calls pass arguments with `with` / `and`.
```epl
describe divide as "Divides a by b safely"
to divide taking a, b
    check that b is not 0
    return a divided by b
!

set result by divide with 10 and 2
show result
```

Errors are catchable, and carry a message:
```epl
attempt
    set config as read file "~/app/config.json"
if fails then
    show "Could not load config: " plus error message
!
```

Your own activities can raise errors the same way:
```epl
to withdraw taking balance, amount
    if amount is greater than balance then
        fail with "insufficient funds"
    !
    return balance minus amount
!
```
</details>

<details>
<summary><strong>🕸️ Graph Data Structures (v1.3)</strong></summary>

Graph structures are built right into the language.
```epl
set network as graph

link customer to store in network
link store to warehouse in network

set path as route from customer to warehouse in network
show path
```
</details>

---

## 🌐 The Full Stack Vision

EPL handles the entire stack in one human-readable syntax:

| Extension | Purpose | Output |
|-----------|---------|---------|
| **`.EP`** | Logic, backend, system automation *(v1.8)* | Terminal / Daemon |
| **`.EPF`** | Frontend Dashboards & 3D Scenes | Live `.html` & 3D WebGL files |
| **`.EPD`** | Semantic Index — LLM-navigable index of your codebase | Read-only context file |

### v1.8 System Runtime primitives at a glance

```epl
set content as read file "~/nova/logs/chat.jsonl"
set volume  as run "wpctl get-volume @DEFAULT_AUDIO_SINK@"
set ts      as now
set reply   as send json payload to socket "/tmp/nova_tts.sock"
set result  as post json body to "http://localhost:11434/api/generate"
set spoken  as field "response" from json result
append spoken to file "~/nova/logs/exec_history.jsonl"
serve on socket "/tmp/nova_executioner.sock" using handle_connection
```

<details>
<summary><strong>🎨 See an .EPF Frontend Example</strong></summary>

EPL generates complete HTML dashboards with Chart.js using purely declarative English:
```epf
make page saved as "dashboard.html" styled as "dark"

    heading "My Dashboard"
    paragraph "Welcome to the EPL-powered dashboard."
    
    section "Charts"
        make line chart for x axis as months and y axis as revenue titled "Revenue"
    !
!
```
</details>

<details>
<summary><strong>🌍 Generate 3D Scenes (v1.6)</strong></summary>

With v1.6, `.EPF` files now support generating complete interactive 3D scenes using simple English:
```epf
make scene saved as "orbital.html"
    create canvas with width 100% and height 100vh
    draw ring for radius 150
    draw node at angle 45 distance 150 named "Task A"
!
```
</details>

<details>
<summary><strong>🔌 Native System Runtime (v1.8)</strong></summary>

EPL v1.8 adds POSIX-native I/O directly to the language. Use EPL as a real system automation layer:

```epl
# Read system state
set cpu as run "grep -m1 'cpu MHz' /proc/cpuinfo"
set api_key as get env "N8N_API"

# Call an AI model. v1.9: build JSON as a value, don't hand-splice strings.
set request as parse json "{\"model\":\"llama3.2:1b\",\"stream\":false}"
set response as post json (to json request) to "http://localhost:11434/api/generate"
set spoken as field "response" from json response

# IPC to TTS daemon
set msg as parse json "{\"priority\":1}"
set ok as send json (to json msg) to socket "/tmp/nova_tts.sock"

# Run your own socket server
serve on socket "/tmp/my_service.sock" using handle_request
```

This program touches things outside its own folder, so the operator grants them
in `permissions.txt` next to it:

```text
allow running commands
allow network to localhost:11434
allow sockets in /tmp
allow environment variable N8N_API
```

See [`EPL_v1.8_System_Runtime.md`](documentation/EPL_v1.8_System_Runtime.md) for the full reference
and [`Permissions.md`](documentation/Permissions.md) for the permission rules.
</details>

---
<div align="center">
</div>
