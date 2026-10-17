# DEVLOG — correções, melhorias e sugestões

Registro contínuo do que foi corrigido, melhorado ou identificado como sugestão de melhoria.
Formato: **[tipo]** descrição — arquivo(s).

Tipos: `novo` (funcionalidade nova), `bug` (corrigido), `melhoria` (feita), `compat` (versão/SO), `docs`, `sugestão` (identificado, **não** feito).

---

## 2026-10-17 — Debugger de scripts + animações de spritesheet

Motivação: comparando com outros servidores MCP para Godot, as maiores lacunas eram depurador (breakpoints/pilha/variáveis) e montar animações de AnimatedSprite2D a partir de spritesheets.
Contagem: 167 → **172 ferramentas** (Lite 77 → **81**), 23 → **24 categorias**; read-only 61, destrutivas 14.

### Funcionalidades novas

- **[novo] Categoria Debugger (4 ferramentas)**, via o **Debug Adapter (DAP) do próprio editor** (porta 6006). O editor já é o depurador dos jogos iniciados com `play_scene`, então não há processo extra nem "attach". — `core/dap_client.gd`, `handlers/debugger.gd`
  - `debug_set_breakpoints` (Lite): define/limpa os breakpoints de um `.gd`, valida as linhas e devolve o código de cada linha. Vale também com o jogo já rodando.
  - `debug_get_state` (Lite, ro): mostra se o jogo está pausado e por quê (breakpoint, step ou **erro de script com a mensagem**, ex.: `Invalid access of index '5'...`), a pilha com a linha de código de cada frame e os locals/members (dicionários/arrays/objetos expandidos até `depth`).
  - `debug_control` (Lite): `continue`, `next`, `step_in`, `step_out`, `pause`, `wait` (espera um breakpoint ou erro). Os passos devolvem a nova posição.
  - `debug_evaluate` (destructive): avalia uma expressão no frame pausado, com acesso aos locals e members.
  - O cliente DAP conecta na inicialização do plugin e tenta de novo a cada 5 s, então pausas são detectadas mesmo antes de usar uma ferramenta de debug.
- **[novo] `add_sprite_animation`** (Animation, Lite): cria ou substitui uma animação num `SpriteFrames` a partir de uma spritesheet (`hframes`/`vframes` ou `frame_size`; `frames` = `[0,1,2]`, `"0-5"`, `"5-0"`, `"0,2,4"`, `"row:1"`) ou de uma lista de imagens; aceita `fps`, `loop`, `replace`/append e `autoplay`. Alvo: AnimatedSprite2D/3D (com undo) ou um `.tres`. Se o nó usa um `.tres` externo, ele é editado no lugar (padrão de snapshot) e salvo; o undo restaura o arquivo. — `handlers/animation.gd`

### Correções e melhorias

- **[melhoria] Jogo pausado no depurador não trava mais as outras ferramentas.** Antes, com o jogo parado num breakpoint (ou num erro de script), qualquer `runtime_*` esperava até o timeout de 15 s e `play_scene` esperava 8 s à toa. Agora o relay retorna `GAME_PAUSED` na hora, com o motivo, e `play_scene`/`runtime_status` informam `paused_in_debugger`. — `core/mcp_server.gd`, `handlers/scene.gd`, `handlers/runtime.gd`
- **[melhoria] Passos não entram no código do MCP.** Um `print()` do usuário chama o Logger do runtime (GDScript), e o `next` parava dentro de `mcp_runtime.gd`. Os passos agora continuam até sair de `res://addons/godot_mcp/`. — `handlers/debugger.gd`
- **[bug] `reload_filesystem` retornava antes da importação** dos arquivos novos (o scan termina e a importação é agendada alguns frames depois), e um `load()` logo em seguida falhava com "not found". Agora espera vários frames ociosos seguidos. Afeta qualquer fluxo "criar arquivo → reload → usar". — `handlers/editor.gd`
- **[bug] `runtime_evaluate` não estava marcado como destrutivo**, embora o README dissesse que estava (para o preset `standard` pedir confirmação antes de rodar código arbitrário no jogo). Corrigido. — `server/src/tools/runtime.ts`
- **[compat] Peculiaridades do DAP do Godot 4.7** contornadas: sem resposta a `stepOut` (emulado com `next` até a pilha diminuir); `attach` falha sem jogo rodando (dispensado); `setBreakpoints` sem `source.name`/`checksums` gera erros "Bug: Dictionary::operator[]" no engine (agora enviados).

### Decisões

- **`debug_set_variable` foi implementado e removido:** o DAP do Godot 4.7 anuncia `supportsSetVariable`, mas **ignora** o pedido (não responde e o valor não muda). Achei melhor não entregar uma ferramenta que não funciona.
- **Debugger como categoria própria:** não se encaixa em Runtime (que fala com o autoload do jogo) nem em Testing; usa outro canal (DAP).

### Testado

- Debugger com janela (GUI) e headless: breakpoint, pausa já no `_ready` (antes da ponte do runtime conectar), pilha de 2 níveis, locals/members, dicionário expandido, `evaluate` (`local_a + hp` = 52, array), `step_in` → `_helper:13`, `step_out` → `_ready:10` (2 passos), `next` pulando o Logger do addon, `pause` (pilha vazia com explicação), `continue`, erro em tempo de execução capturado com mensagem e linha, guarda `GAME_PAUSED` e casos de erro (linha fora do arquivo, não-.gd, arquivo inexistente, jogo não rodando, ação inválida).
- SpriteFrames: grade, `row:1`, intervalo invertido, `frame_size`, lista de imagens, append preservando fps/loop, `.tres` novo, `.tres` externo atribuído ao nó com undo/redo (arquivo restaurado), `autoplay` tocando no jogo (`walk`, frame avançando) e 8 casos de erro.

### Sugestões (não implementadas)

- **[sugestão] `debug_set_variable`** quando o DAP do Godot passar a implementar `setVariable` (testar em versões futuras); ou contornar com um comando no runtime, que porém não funciona com o jogo pausado.
- **[sugestão] Breakpoints condicionais / por contagem de hits:** o DAP do Godot não suporta `condition`; dá para emular parando, avaliando a condição com `evaluate` e continuando sozinho (custa uma pausa por hit).
- **[sugestão] `debug_get_state` com `breakpoints` do editor:** hoje lista só os definidos pelo MCP; os definidos à mão no editor não aparecem (o DAP não tem "listar"). `ScriptEditor` pode expor isso em versões futuras.
- **[sugestão] SpriteFrames: `separation`/`margin`** para spritesheets com espaçamento entre células, e `frame_duration` por frame.
- **[sugestão] Ferramenta de undo/redo** (`editor_undo`/`editor_redo`): nos testes precisei usar `execute_editor_script` para desfazer; seria útil para a IA reverter os próprios passos.

---

## 2026-10-16 — Migração para Godot 4.7.2 + screenshots, recursos e instalador

Ambiente de teste: Windows 11, Godot 4.7.2-stable (`C:\godot\Godot_v4.7.2-stable_win64.exe`), Node 24, GPU NVIDIA (renderer Compatibility/opengl3 no modo `gui`).
Contagem: 163 → **167 ferramentas** (Lite 76 → **77**), 23 categorias.

### Funcionalidades novas

- **[novo] `screenshot_camera`** (Editor, Lite) — renderiza o que uma Camera2D/Camera3D específica vê, sem torná-la a câmera atual. No editor usa um SubViewport temporário que compartilha o `World2D`/`World3D` da cena; com `target=runtime` (ou `auto` com o jogo conectado) o comando é repassado ao jogo (`camera_shot` em `mcp_runtime.gd`). Parâmetros: `node_path`, `target`, `width`, `height`, `max_width`. — `core/capture.gd`, `handlers/editor.gd`, `runtime/mcp_runtime.gd`
  - Categoria **Editor**: a ferramenta opera sobre a cena editada (o caso principal) e fica ao lado de `editor_screenshot`; o modo runtime é só um `target`, como em `assert_property`/`get_performance_monitors`.
  - Entrou no **Lite**: verificar visualmente "o que o jogador vê" é central no fluxo de trabalho. 77 ferramentas continuam abaixo do limite típico dos clientes.
  - Camera2D no editor: a transformação é calculada a partir das propriedades (zoom, offset, anchor, rotação e limites), porque a Camera2D não atualiza o viewport no editor. *Smoothing* é ignorado no editor; no runtime usa `get_screen_center_position()`.
  - UI em `CanvasLayer` não entra (não faz parte do world). Em cenas 3D sem `WorldEnvironment`, o editor mostra o céu de pré-visualização, e o jogo não.
- **[novo] `screenshot_node`** (Editor) — renderiza um nó isolado (2D, Control ou 3D, com filhos) num SubViewport temporário, enquadrado automaticamente pelo rect/AABB. 3D ganha câmera (vista 3/4 frontal, distância calculada pelos 8 cantos da AABB) e luz temporárias. Fundo `transparent` ou qualquer cor. Parâmetros: `node_path`, `size` (número = maior lado, ou `Vector2`), `background`, `padding`.
  - A cópia é feita **sem scripts** (`DUPLICATE_USE_INSTANTIATION`) para não executar lógica de jogo/@tool, mas o desenho de scripts @tool não aparece.
- **[novo] `delete_resource`** (Resource, destructive) — apaga o arquivo e os sidecars `.import`/`.uid`, mandando para a **lixeira do SO** quando possível (recuperável), com fallback para exclusão direta. Antes de apagar, lista quem referencia o arquivo (path, `uid://` ou `class_name`); com referências e sem `force=true`, retorna `HAS_REFERENCES` com a lista. Protege `project.godot`, `.godot/` e o próprio addon. Se o arquivo for a cena aberta, fecha a aba; se estiver aberto em outra aba, retorna `IN_USE`. — `handlers/resource.gd`
- **[novo] `reimport_files`** (Resource) — reimporta arquivos específicos com `EditorFileSystem.reimport_files()`, **um arquivo por frame** (o `reimport_files` bloqueia enquanto importa; lotes pequenos mantêm o WebSocket e o heartbeat vivos), esperando scan/import terminarem com `process_frame`. Reporta `skipped` (sem `.import`/não encontrado), `failed` e erros do log. `timeoutMs` de 10 min. — `handlers/resource.gd`
- **[novo] Instalador** `server/src/scripts/install.ts` — `node dist/index.js install <projeto>` (também `npm run setup -- <projeto>` e `godot-mcp install` via `bin`). Valida `project.godot`, copia o addon (pergunta antes de sobrescrever, `--force`), ativa o plugin e o autoload `MCPRuntime` editando `project.godot` linha a linha (preserva o resto do arquivo e o CRLF, sem duplicar), cria ou mescla a config do cliente (`--client claude|cursor|windsurf|cline`, separados por vírgula), `--lite` e `--preset readonly|standard|full` (mescla em `.claude/settings.json` sem duplicar regras). Valida todos os JSON **antes** de mexer em qualquer coisa. Sem dependências novas (só stdlib do Node). — `server/src/scripts/install.ts`, `server/src/index.ts`, `server/package.json`

### Correções

- **[bug] JSON inválido enviado pelo plugin quando havia caracteres de controle.** O `JSON.stringify` do Godot só escapa `\b \f \n \r \t`. Outros caracteres de controle (ex.: o `ESC` das cores ANSI que o Godot 4.5+ imprime nas barras de progresso) saíam crus, e o `JSON.parse` do Node rejeita a mensagem inteira. Isso quebrava o `get_editor_errors` e qualquer retorno contendo esses caracteres. A nova função `Codec.json_text()` escapa o restante como `\u00XX` e é usada pelo servidor do editor e pelo runtime. — `core/codec.gd`, `core/mcp_server.gd`, `runtime/mcp_runtime.gd`
- **[bug] Smart parsing: `"Color(1,0,0)"` virava preto em silêncio.** O exemplo que está na própria documentação e no schema: `str_to_var` só aceita `Color` com 4 componentes e retorna `null` para 3; o fallback então devolvia `Color(0,0,0,1)` sem erro. Novo `_color_ctor` aceita 3 ou 4 componentes. Afetava **todas** as ferramentas que recebem cor. — `core/codec.gd`
- **[bug] `open_scene` dizia sucesso quando a cena não abria** (retornava `root: null`). Isso acontece, por exemplo, com dependências faltando: no GUI o editor mostra "Corrigir dependências" e não abre. Agora retorna `OPEN_FAILED` com `missing_dependencies`. — `handlers/scene.gd`
- **[bug] Corrida entre `stop_scene` e `play_scene`.** Logo após parar, a conexão do jogo antigo ainda estava aberta, então `play_scene` reportava `runtime_connected: true` e a chamada seguinte falhava com `GAME_STOPPED`. Agora `stop_scene` espera a ponte cair (até 3 s) e `play_scene` espera uma conexão **nova**. — `handlers/scene.gd`
- **[bug] `editor_screenshot viewport=2d|3d` devolvia imagem 2×2** quando a tela principal correspondente não estava visível. Por consequência, `capture_baseline_screenshot`/`compare_screenshot` "passavam" comparando 2×2. Agora `capture_editor_image` troca de tela temporariamente e restaura a anterior. — `handlers/editor.gd`
- **[bug] Logs capturados com códigos ANSI.** As mensagens passam por `Codec.strip_ansi()` antes de entrar no buffer (editor e jogo). — `core/log_capture.gd`, `runtime/mcp_runtime.gd`
- **[melhoria] Ruído de barra de progresso no buffer de logs.** O editor headless do 4.5+ imprime `[ 25% ] etapa | ...` / `[ DONE ] etapa` para cada tarefa, enchendo o buffer de 2000 entradas. Essas linhas (nível `info`) agora são descartadas. — `core/log_capture.gd`
- **[bug][compat Windows] `dev/mcp_e2e.mjs` não rodava no Windows.** O `import()` recebia o caminho absoluto `C:\...` (o loader ESM exige `file://`). Corrigido com `pathToFileURL`. — `dev/mcp_e2e.mjs`
- **[bug][compat Windows] `dev/run_editor.sh` testava uma cópia velha do addon.** No Git Bash, `ln -s` copia silenciosamente em vez de criar link, e as edições no addon não chegavam ao `dev/testproj` depois da primeira execução. No Windows agora é criada uma *junction* (PowerShell `New-Item -ItemType Junction`), e uma cópia antiga é substituída (nunca faz `rm -rf` num link). — `dev/run_editor.sh`
- **[bug] Mensagem fixa "all 163 tools" no modo Lite** → agora usa a contagem real. — `server/src/index.ts`

### Melhorias

- **[melhoria] Busca de referências centralizada** em `utils.find_references()` (+ `text_files()`, `uid_of()`), usada por `find_references` (batch) e `delete_resource`. A regex de `class_name` agora é compilada uma vez, e não uma por arquivo. — `core/utils.gd`, `handlers/batch.gd`

### Compatibilidade 4.7

- **[compat]** Alvo do projeto agora é **Godot 4.7** (testado no 4.7.2): README, CLAUDE.md, mensagem de "não conectado" do servidor e `dev/template/project.godot` (`config/features=PackedStringArray("4.7")`).
- Baseline no 4.7.2 **antes** das mudanças: 163/163 comandos registrados, `mcp_e2e` ok, runtime (jogo headless) ok, 0 `SCRIPT ERROR`. Os únicos problemas específicos do 4.5+/4.7 foram o JSON com ANSI e o ruído de progresso (acima).
- Os fallbacks para < 4.5 foram mantidos (são inofensivos); veja as sugestões.

### Documentação

- **[docs]** README: Quick start com o instalador (opção A) e manual (opção B), números atualizados (167/77, 60 read-only, 12 destructive), tabela de categorias, requisito Godot 4.7+, layout com `capture.gd` e `install.ts`.
- **[docs]** CLAUDE.md: alvo 4.7, novos arquivos, passo "registrar no DEVLOG", notas de Windows, teste do instalador, e novas *gotchas* (wire format, `Color` com 3 componentes, SubViewport/`canvas_transform`, câmeras e tradução em cópias, viewports 2×2, cenas com dependências faltando).
- **[docs]** `plugin.cfg`, `.claude/commands/{add-tool,test-godot}.md`, `server/package.json` (descrição) com os números/versão novos.

### Sugestões (não implementadas)

- **[sugestão] Remover os fallbacks de Godot < 4.5** agora que o alvo é 4.7: `_check_only` em `script.gd` (abre um processo Godot para validar script), o tail do arquivo de log em `mcp_runtime.gd`, as guardas de `Logger`/`close_scene` e as notas "Godot < 4.5". Simplifica o código, mas quebra de vez quem usar 4.4.
- **[sugestão] `delete_scene` duplica a busca de referências** (e só procura pelo path, não pelo `uid://`). Poderia usar `u.find_references()` ou virar um caso de `delete_resource`.
- **[sugestão] `add_mesh_instance` (e outros `add_*`) não aceitam `properties`** como o `add_node`: `position`/`scale` passados dentro de `properties` são ignorados em silêncio. Seria bom aceitar `properties` em todos, ou avisar sobre chaves desconhecidas.
- **[sugestão] `screenshot_node` no runtime** (renderizar um nó isolado do jogo rodando) e opção `include_scripts` para incluir desenho de scripts @tool.
- **[sugestão] `reimport_files`**: agrupar arquivos por tempo decorrido (ex.: até ~200 ms por frame) em vez de 1 por frame, para acelerar lotes grandes de arquivos pequenos.
- **[sugestão] `delete_resource`** não limpa o cache em `.godot/imported/` (o editor ignora entradas órfãs, mas elas ocupam espaço).
- **[sugestão] `compare_screenshot`** deveria recusar ou avisar quando as imagens são minúsculas (≤ 16 px), mesmo depois da correção da troca de tela.
- **[sugestão] Instalador via `npx` sem clonar:** hoje `npx godot-mcp` só funciona depois de `npm link`/publicação. Publicar no npm (ou adicionar um `package.json` na raiz para `npx github:luanmcosta/godot-mcp install ...`) permitiria instalar com um comando.
- **[sugestão] `.gitattributes`** com `* text=auto eol=lf`: no Windows o git converte para CRLF ao fazer checkout, o que pode quebrar os `dev/*.sh` no bash.
- **[sugestão] Bump de versão** (`1.0.0` → `1.1.0`) em `server/package.json`, `plugin.cfg`, `connection.ts` e `index.ts` no próximo release (checklist do CLAUDE.md), já que há ferramentas novas.
- **[sugestão] Ruído do engine em headless:** `save_scene` gera `ERROR: Parameter "t" is null` (miniatura com o renderer dummy). Não é do plugin; pode ser filtrado nos testes.
- **[sugestão] `dev/wsclient.mjs`** derruba o processo com JSON inválido; poderia capturar o erro e mostrar a mensagem crua (a causa foi corrigida no plugin, mas o cliente de teste continua frágil).
- **[sugestão] Testar em macOS/Linux:** o instalador resolve os caminhos de cada SO (VS Code/Cline, Windsurf) por código, mas só foi executado no Windows.
