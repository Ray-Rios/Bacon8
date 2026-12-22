// The rich text editor's hook (rich_editor.ts).
import { LiveViewHook } from './liveview';

export interface TextSelection {
  start: number;
  end: number;
  text: string;
}

export interface RichEditorHook extends LiveViewHook {
  [helper: string]: any;
}
