export type {ObjectIcon} from "./sidebar/types";
import type {ObjectIcon} from "./sidebar/types";

// Mirrors HasColor::NAMES. See color_label.css for how each one is drawn.
export type ColorName = "crimson" | "orange" | "lime" | "teal" | "blue" | "indigo" | "magenta" | "slate";

export type Document = {
  id: string,
  title: string,
  icon?: ObjectIcon | null,
  color?: ColorName | null,
  // Title with the icon put back on the front, for editing. See HasIcon.
  titleForEditing?: string,
}

// Make sure you keep it in sync with SpaceBlueprint's :react view
export type Space = {
  id: string,
  name: string,
  icon?: ObjectIcon | null,
  hierarchy: number[],
}

export type User = {
  createdAt: string, //date
  email: string,
  firstName: string,
  id: number,
  lastName: string,
  organizationRole: number
  updatedAt: string, //date
  // Name, or the email when there is none. See User#display_name.
  displayName?: string,
  avatarUrl?: string | null,
}

export type Table = {
  archived: boolean,
  createdAt: string, //date
  icon?: ObjectIcon | null,
  color?: ColorName | null,
  id: string,
  name: string,
  // Name with the icon put back on the front, for editing. See HasIcon.
  titleForEditing?: string,
  organizationId: number,
  spaceId: number,
  updatedAt: string, //date
}

export type Version = {
  sequentialId: number,
  contentBlocks: unknown,
  contentHtml: string,
  documentId: number,
  createdAt: string, //date
  updatedAt: string, //date
  operations: string, //JSON
}