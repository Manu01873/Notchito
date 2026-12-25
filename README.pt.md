<div align="center">
<img src="docs/icon.png" width="96" alt="">

# Notchito

A tua música, lembretes, ficheiros e Claude Code no notch do MacBook.<br>
Grátis, de código aberto e quase sem gastar bateria.

[**Descarregar**](../../releases/latest/download/Notchito.zip) · [Instalar em 2 minutos](#instalar) · [English](README.md)

<img src="docs/preview.png" width="760" alt="O notch fechado com a capa da música, e o painel aberto com música, lembretes e Claude">

<sub>Ilustração da interface.</sub>
</div>

## O que faz

Passa o rato no notch e ele abre. Afasta o rato e ele fecha.

- **Spotify:** capa e barras de som no notch fechado, e botões para pausar, saltar e avançar no aberto.
- **Lembretes:** vê o que vem a seguir, conclui ou cria um novo.
- **Ficheiros e AirDrop:** arrasta um ficheiro na direção do notch e guarda-o lá para depois, ou envia-o por AirDrop.
- **Histórico do que copias:** as últimas 50 coisas, a um clique.
- **Temporizador de estudo:** 5, 25 ou 50 minutos, sempre à vista.
- **Claude Code:** avisa quando o Claude precisa de uma resposta ou acabou. Só funciona se o ligares.

Está em português num Mac em português, e em inglês nos outros.

## Instalar

Precisas do macOS 14 ou mais recente. Foi feito para MacBooks com notch.

1. [Descarrega o **Notchito.zip**](../../releases/latest/download/Notchito.zip) e faz duplo clique para o abrir. Na página das versões, "Source code" é o código, não a app.
2. Arrasta o **Notchito** para a pasta **Aplicações** e abre-o.
3. O macOS vai dizer que não consegue verificar a app. Carrega em **OK** ou **Concluído**, e não em mover para o Lixo.
4. Abre **Definições do Sistema > Privacidade e Segurança**, desce até ao fundo e carrega em **Abrir na mesma**. Confirma.

Só fazes os passos 3 e 4 uma vez. Depois passa o rato no notch.

**Porquê o aviso?** A Apple só verifica apps de quem paga 99 USD por ano, e este é um projeto grátis que não o faz. O código está todo aqui, e o ficheiro que descarregas é [feito pelo GitHub](../../actions) a partir dele. Se preferires não confiar no ficheiro, [compila tu a app](#compilar).

### Autorizações

O macOS pede cada uma quando usas essa função pela primeira vez. Podes recusar, e o resto continua a funcionar.

| Autorização | Para quê |
| --- | --- |
| Controlar o Spotify | Capa, posição e botões |
| Lembretes | Mostrar, concluir e criar lembretes |
| Colar de outras apps | Histórico do que copias |

### Se alguma coisa não funcionar

- **Não aparece nada:** a app não tem janela nem ícone na Dock. Passa o rato no notch.
- **Não aparece a música:** só funciona com a app do Spotify, não com o Spotify no browser. Vê em Definições do Sistema > Privacidade e Segurança > Automatização.
- **O Mission Control abre quando arrasto um ficheiro:** larga-o assim que o painel abrir, antes de tocares no topo do ecrã.
- **Para sair:** abre o notch, carrega na roda dentada e em **Sair do Notchito**.

Para o resto, [abre um issue](../../issues) com o modelo do Mac e a versão do macOS.

## Privacidade

Sem conta e sem estatísticas. A app só vai à internet buscar a capa da música. O histórico do que copias fica na memória e desaparece quando sais, e ignora o que os gestores de palavras-passe marcam como privado. Os ficheiros que guardas no notch são cópias, em `~/Library/Application Support/Notchito`.

Os avisos do Claude acrescentam [hooks](https://code.claude.com/docs/en/hooks) a `~/.claude/settings.json`, depois de guardar uma cópia ao lado. Passam só a sessão, a pasta e o nome da ferramenta, nunca o que escreves. Funcionam com sessões do Claude Code no teu Mac, não com conversas normais.

## Compilar

Precisas das ferramentas da Apple (`xcode-select --install`), mas não do Xcode completo.

```sh
git clone https://github.com/Manu01873/Notchito.git
cd Notchito
./build.sh install
```

## Desinstalar

Desliga os avisos do Claude nas definições da app, se os usares. Sai da app e apaga o Notchito das Aplicações e a pasta `~/Library/Application Support/Notchito`.

## Licença e testes

[MIT](LICENSE). Escrito com o [Claude Code](https://claude.com/claude-code). Sem ligação à Apple, ao Spotify ou à Anthropic. Até agora só foi testado num MacBook Air M5 com macOS 27.
