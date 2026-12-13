# Design decisions and limitations

## App-level navigation

SideAgents associates each icon with a macOS application bundle. Clicking an icon returns to that app. This keeps one stable target per app, even as conversations change. Multiple conversations in the same app share a single icon. A bounce cannot identify or open a specific conversation.

## Reading the sidebar

The left edge shows running state and connectivity. The upper-right badge mirrors the app’s notification label. The right edge shows quota information when available. Keeping these indicators separate lets the user check an app before switching to it.

Height and color can convey different remaining balances. A long red bar can mean that the current five-hour window has ample capacity while the weekly balance is below 20%. The tooltip provides the numerical values. The display depends on data freshness and availability in Cockpit Tools.

## File handoff

A user can hold a file over a supported app icon to bring it forward, or release the file on the icon and drag it from the temporary shelf. In both cases, the user selects the destination conversation. SideAgents does not send messages, approve requests or transfer chat history between providers.

## Related projects

[AgentDock](https://github.com/jstarfruits/AgentDock) provides a floating session view and workspace navigation. [CodexBar](https://github.com/steipete/CodexBar) tracks usage across multiple providers. [AgentBar](https://github.com/michalstrnadel/AgentBar) handles approval prompts from the menu bar. These projects are independent of SideAgents.

## Questions for usability testing

- How long does it take to return to the correct app and conversation after a request appears?
- Can users distinguish a low weekly balance from a low five-hour balance without opening the tooltip?
- How often does a user switch to the right app but end up in the wrong conversation?
