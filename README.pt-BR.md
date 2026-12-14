# omarchy-bt-keyboard

Digite a senha do disco com um **teclado Bluetooth** na tela de desbloqueio do boot do Omarchy.

O Omarchy criptografa o disco inteiro, e a tela de senha roda antes de o sistema que conhece o Bluetooth iniciar. Por isso, hoje ela só aceita teclado com fio ou com receptor 2.4 GHz. Este projeto adiciona um hook pequeno do mkinitcpio que sobe só o necessário de Bluetooth para um teclado que você já pareou.

> **Status:** funcionando na máquina do autor (veja [Hardware testado](#hardware-testado)). Relatos com outros teclados e controladores são muito bem-vindos: são eles que decidem se isso pode ser proposto ao próprio Omarchy.

[Read in English](README.md)

## Como funciona

- O hook `bt-keyboard` roda logo antes do hook `encrypt` do Omarchy, no mesmo initramfs busybox.
- No boot, ele sobe um barramento D-Bus privado e o `bluetoothd`, e carrega `btusb`, `uhid`, `cmac` e `ecdh_generic` (teclados Bluetooth LE precisam dos três últimos). O teclado reconecta enquanto a tela de senha espera.
- Antes de passar para o sistema real, ele encerra os dois processos, e o `bluetooth.service` normal assume o teclado.
- Entra na imagem de boot só o pareamento **desse** teclado. Nada de `/etc/shadow`, de outros dispositivos ou do `machine-id` real. Do `/etc/passwd`, entra só uma linha de root sem senha, porque o `dbus-daemon` não sobe sem ela.
- Nunca quebra um build. Se faltar alguma coisa (o teclado foi despareado, o bluez foi removido), o hook emite um aviso e se desliga. A atualização de kernel sempre gera uma imagem que boota.
- Funciona com o splash do Omarchy e com os dois bootloaders: as imagens são refeitas com `omarchy-boot-rebuild`, ou `limine-mkinitcpio` em Omarchy mais antigo.

## Segurança: leia antes

As chaves de pareamento do teclado passam a ficar dentro da imagem de boot, na partição de boot, que **não é criptografada**.

Alguém com acesso físico ao disco conseguiria copiar essas chaves e, depois, decifrar o tráfego de rádio do teclado, inclusive a senha do disco sendo digitada. É um ataque direcionado e trabalhoso, mas é uma redução real na segurança, num sistema em que o Omarchy confia tudo à criptografia do disco.

Se isso pesar para você, use um receptor 2.4 GHz. Muitos teclados Logitech (o MX Keys Mini incluso) funcionam com o receptor Logi Bolt, que pode ser pareado no Linux pelo Solaar e não precisa de ajuste nenhum.

## Requisitos

- Omarchy em x86 com criptografia de disco: o initramfs busybox padrão com o hook `encrypt`. Apple Silicon (initramfs systemd) não é suportado.
- O teclado pareado e conectado no Omarchy (menu → Setup → Bluetooth). O instalador marca o teclado como confiável se precisar.
- Um controlador Bluetooth que use o driver `btusb`, o que cobre a maioria dos notebooks e desktops. Outros não foram testados.

## Instalar

```bash
git clone https://github.com/Davidfdesousa/omarchy-bt-keyboard.git
cd omarchy-bt-keyboard
bash install.sh
```

Rode como seu usuário; ele pede `sudo` quando precisa. Nesta ordem, ele:

1. Confere o boot, acha o teclado pareado e o adaptador, e lê no log do kernel quais firmwares o controlador carregou.
2. Mostra o plano e o aviso de segurança, e pede confirmação.
3. Faz uma **imagem de teste** em `/tmp` e confere se tudo que é necessário entrou.
4. Só então refaz as imagens de boot reais.

Se algo falhar antes do último passo, ele desfaz o que instalou e as imagens de boot ficam intactas.

Opções: `bash install.sh AA:BB:CC:DD:EE:FF` escolhe um teclado específico, e `--debug` faz o `bluetoothd` gravar log detalhado no boot.

## No boot

- No primeiro reboot, deixe um teclado com fio por perto.
- Na tela de senha, aperte uma tecla no teclado Bluetooth para acordá-lo, espere 2 a 3 segundos e digite a senha.
- O teclado precisa estar no canal Easy-Switch (ou equivalente) pareado com este computador.

## Manutenção

- **Pareou o teclado de novo:** refaça as imagens de boot (`sudo omarchy-boot-rebuild`). O hook copia as chaves atuais a cada build.
- **Trocou de teclado:** rode `bash install.sh` de novo.
- **Hibernação:** o hook também roda quando o PC volta da hibernação. Se o Bluetooth se comportar estranho depois disso, `sudo systemctl restart bluetooth` resolve.

## Diagnóstico

Depois do boot, os logs da tela de senha ficam em `/run/bt-keyboard/` (`bluetoothd.log` e `dbus.log`). Para log detalhado, rode `bash install.sh --debug` e reinicie.

- `Unable to get on D-Bus`: o D-Bus não subiu; veja o `dbus.log`.
- Erro de firmware no `journalctl -k -b`: falta um arquivo em `BT_KEYBOARD_FIRMWARE`, em `/etc/mkinitcpio.conf.d/zz-bt-keyboard.conf`.
- `input-hog profile accept failed`: o `uhid` não carregou.

Para pedir ajuda, abra uma issue com o teclado, o controlador, a versão do Omarchy e esses dois logs.

## Desinstalar

```bash
bash uninstall.sh
```

Esse comando remove os três arquivos abaixo e refaz as imagens de boot.

## Arquivos instalados

- `/etc/initcpio/install/bt-keyboard`: o que entra na imagem de boot.
- `/etc/initcpio/hooks/bt-keyboard`: o que roda no boot.
- `/etc/mkinitcpio.conf.d/zz-bt-keyboard.conf`: teclado, adaptador, módulos, firmware e a inserção do hook antes do `encrypt`. Fica depois do `00-omarchy-hooks.conf` na ordem de leitura, então sobrevive às atualizações do Omarchy.

## Hardware testado

- Logitech MX Keys Mini (Bluetooth LE), controlador Intel (firmware `intel/ibt-0041-0041`), Omarchy 4.6.1, Limine.

Testou no seu? Abra uma issue com o template **Hardware report**, funcionando ou não.

## Trabalhos anteriores

- [mkinitcpio-bluetooth](https://github.com/irreleph4nt/mkinitcpio-bluetooth) (AUR) e os contornos que a comunidade compartilhou na discussão do Omarchy sobre teclado Bluetooth na tela de senha (antiga issue #1744). Este projeto parte da mesma ideia e a adapta ao Omarchy: sem pacote AUR, só as chaves de um teclado na imagem, build de teste antes de mexer no boot, firmware detectado sozinho e builds que nunca falham por causa dele.

## Licença

[MIT](LICENSE)
