// Phoenix's own JavaScript comes from the hex packages (deps/), which ship no types.
declare module 'phoenix' {
  export const Socket: any;
  export type Socket = any;
}
declare module 'phoenix_live_view' {
  export const LiveSocket: any;
  export type LiveSocket = any;
}
