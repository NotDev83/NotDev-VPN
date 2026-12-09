<!-- ===================== HEADER ===================== -->
<p align="center">
  <img src="https://capsule-render.vercel.app/api?type=waving&color=0:0B1020,45:1D4ED8,100:7C3AED&height=250&section=header&text=NotDev%20VPN&fontSize=58&fontColor=FFFFFF&animation=fadeIn&fontAlignY=38&desc=A%20powerful%20Windows%20VPN%20client&descAlignY=60&descAlign=50&descSize=19" alt="NotDev VPN header" />
</p>

<p align="center">
  <img src="https://readme-typing-svg.herokuapp.com?font=Fira+Code&weight=600&size=19&pause=1100&color=60A5FA&center=true&vCenter=true&width=720&lines=One+desktop+app.+Multiple+ways+to+connect.;Flexible+VPN+protocols+and+core+engines;Smart+routing+and+advanced+DNS+controls;Optional+integrated+Firefox+VPN+edition;Built+for+Windows%2C+refined+by+NotDev" alt="NotDev VPN animated introduction" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Windows%20x64-2563EB?style=for-the-badge&logo=windows&logoColor=white" alt="Windows x64" />
  <img src="https://img.shields.io/badge/Framework-Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Language-Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/License-GPL--3.0-8B5CF6?style=for-the-badge&logo=gnu&logoColor=white" alt="GPL 3.0" />
</p>

<h3 align="center">A modern Windows VPN client focused on flexibility, control and Good experience.</h3>

<p align="center">
  <a href="https://github.com/NotDev83/NotDev-VPN/releases/latest"><strong>⬇️ Download Latest Release</strong></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/NotDev83/NotDev-VPN/issues"><strong>🐛 Report an Issue</strong></a>
</p>

---

## ✨ Feature Highlights

NotDev VPN brings multiple connection technologies together in one native Windows desktop application.

- 🌐 **Multiple connection methods** — VLESS, WARP (WireGuard), MASQUE, SSH, Tor, Psiphon, and Serverless options.
- ⚙️ **Powerful core engines** — integrated Xray and Aether engines, with independent selection and endpoint discovery.
- 🧭 **Flexible traffic routing** — country-based routing presets for Iran, China, and Russia, plus custom bypass, sanction, and block rules.
- 🛡️ **Advanced network controls** — system-wide TUN and Proxy modes, configurable DNS, IPv6, MTU, and LAN proxy sharing.
- ☁️ **Cloudflare Worker integration** — deploy and use a personal Worker relay through your own Cloudflare account.
- 🦊 **Optional Firefox VPN edition** — manage a Firefox VPN account, select regions, check latency, and optionally use a private Worker relay.
- 📊 **Useful connection insights** — public IP, ping, connection status, traffic statistics, and Windows system-tray controls.
- 🔄 **Built-in updater** — check for new releases and use available Full or Delta update packages.

*Available protocols and options depend on the selected connection type, edition, and bundled core.*

## ⬇️ Download

Get the latest version from the **[NotDev VPN Releases](https://github.com/NotDev83/NotDev-VPN/releases/latest)** page.

| Package | Description |
| --- | --- |
| **Installer** | Standard Windows setup experience. |
| **Portable** | Run the application from a folder without a conventional installation. |

## 🪟 Windows Editions

Choose the edition that fits your needs:

- **NotDev VPN Standard** — the complete desktop VPN experience without the integrated Firefox VPN module.
- **NotDev VPN F** — includes the additional Firefox VPN connection workflow.

Both editions share the same main desktop interface and standard connection capabilities. The Firefox VPN integration is optional and is available only in the F edition.

## 🦊 About the Firefox VPN Integration

The F edition includes a dedicated Firefox VPN workflow powered by a separate local core. Sign in with a Firefox Account, choose an available region, and check its latency directly from NotDev VPN.

The integration also supports configurable Remote DNS and dashboard settings, along with an optional private Cloudflare Worker relay. Worker deployment is initiated by the user and uses their own Cloudflare account.

Firefox VPN availability, account eligibility, regional access, and performance are subject to the upstream service and network conditions.

## 🤝 Credits & Open-Source Acknowledgements

NotDev VPN stands on the work of upstream projects and their contributors. We are grateful for the foundations they have provided.

### 🔹 BPB VPN

The foundation of NotDev VPN comes from **[BPB VPN](https://github.com/bia-pain-bache/BPB-VPN)**, an open-source project whose work made it possible to build on an established collection of VPN technologies and bring them together in one application. We want to express our sincere appreciation to the original author and everyone who has contributed to the BPB VPN project.

NotDev VPN takes that foundation in a different direction: a dedicated **Windows desktop application**. This has involved much more than simply wrapping the original project in a desktop window. The codebase has been adapted to Windows, its application structure and workflows have been reshaped for a native desktop experience, and its components have been integrated into a cohesive application with its own identity.

A substantial amount of development has gone into extending and refining that foundation: bringing together connection methods and core components, adapting setup and configuration flows, improving routing and network controls, integrating system-level features, and building a desktop interface designed around everyday Windows use. The installer and portable editions, system-tray behavior, update mechanism, and other Windows-specific details are also part of this independent desktop development.

Throughout this process, the aim has been to respect the original work while making meaningful improvements and creating something that serves a distinct purpose. BPB VPN deserves clear credit for the foundation and inspiration it provided; the work built on top of it represents the ongoing effort to adapt, integrate, maintain, and evolve that foundation as NotDev VPN.

**Thank you to the BPB VPN author and contributors** for sharing your work with the open-source community. Your effort has helped make this project possible, and we deeply appreciate the time, knowledge, and engineering behind it.

### ⚡ Aether Core — CluvexStudio

The Aether connection engine integrated into NotDev VPN is based on **[Aether](https://github.com/CluvexStudio/Aether)**, an open-source, Rust-based user-space core developed and maintained by **[CluvexStudio](https://github.com/CluvexStudio)**. Aether is designed to provide Cloudflare WARP connectivity in restricted network environments, with support for modern tunnel technologies including **MASQUE over HTTP/3 and HTTP/2**. Its architecture brings together tunnel handling, endpoint discovery, and a local proxy interface, providing a capable foundation for applications that need to manage WARP connections.

NotDev VPN incorporates Aether as a dedicated core alongside its other connection engine. Integrating a networking core into a Windows desktop application requires more than including its executable: the application must coordinate how the core is packaged, launched, configured, monitored, and stopped, and how its connection state and local networking interface fit into the desktop experience. NotDev VPN's Aether integration and surrounding application logic are developed to make the core work within the app's Windows-specific architecture and connection workflows.

We are sincerely grateful to **CluvexStudio and all Aether contributors** for creating, maintaining, and sharing this sophisticated networking project with the open-source community. The engineering behind Aether provides valuable capabilities that would be difficult to recreate independently, and we greatly appreciate the continued work invested in its development.

Please visit the [Aether repository](https://github.com/CluvexStudio/Aether) for the upstream source, documentation, releases, contributors, and license information. Aether remains an independent upstream project; its inclusion in NotDev VPN does not imply endorsement by its maintainers.

### 🦊 Arman VPN — Firefox VPN Core

The Firefox VPN edition incorporates a fork of the core from **[Arman VPN](https://github.com/armanlife/arman-vpn-client)**.

We adapted and integrated this core as a separate local component so it could work with NotDev VPN's Windows desktop architecture. This required application-specific changes and integration work across the connection workflow, account management, region selection, relay support, and interaction with the main application.

We have also continued refining the integration with a focus on compatibility, reliability, and a smoother user experience. The goal is not simply to bundle the upstream core, but to make it work cohesively within NotDev VPN while respecting and acknowledging the original project and its contributors.

Many thanks to **Arman** for the original work that made this integration possible. NotDev VPN is an independent project; this integration does not imply endorsement by the upstream author.

### 🌍 Other Projects & Data Sources

We also thank the maintainers of the open-source components, protocol implementations, and GeoIP/GeoSite data sources used by the application. Their respective licenses and notices remain applicable; please refer to the license and notices distributed with the project.

## 🔐 Important Note

NotDev VPN is a connection client, not a guarantee of anonymity or uninterrupted access. Availability, privacy, and connection quality depend on the selected service, configuration, network, and local restrictions. Always use the application in accordance with applicable laws and the terms of the services you connect to.

## 🐞 Issues & Contributions

Found a bug or have an idea to improve NotDev VPN? Please open an issue in the **[NotDev VPN issue tracker](https://github.com/NotDev83/NotDev-VPN/issues)**. Contributions and thoughtful feedback are welcome.

---

## 📸 Screenshots

<table>
  <tr>
    <td width="50%">
      <img src="images/Screenshots/1.png" alt="Wizard">
    </td>
    <td width="50%">
      <img src="images/Screenshots/2.png" alt="Main Screen">
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="images/Screenshots/3.png" alt="Settings">
    </td>
    <td width="50%">
      <img src="images/Screenshots/4.png" alt="Connection">
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="images/Screenshots/5.png" alt="V2ray Config Managment">
    </td>
    <td width="50%">
      <img src="images/Screenshots/6.png" alt="Firefox VPN Region">
    </td>
  </tr>
    <tr>
    <td width="50%">
      <img src="images/Screenshots/7.png" alt="Statistics">
    </td>
    <td width="50%">
      <img src="images/Screenshots/8.png" alt="Delta Update Download">
    </td>
  </tr>
    <tr>
    <td width="50%">
      <img src="images/Screenshots/9.png" alt="About">
    </td>
    <td width="50%">
      <img src="images/Screenshots/10.png" alt="Security Test">
    </td>
  </tr>
   <tr>
</table>

---
