interface StorageArea {
  get<T extends object>(defaults: T, callback?: (items: T) => void): Promise<T>;
  set(items: Record<string, unknown>, callback?: () => void): Promise<void>;
}

declare const chrome: {
  storage: {
    local: StorageArea;
    onChanged: {
      addListener(callback: (changes: Record<string, unknown>, areaName: string) => void): void;
    };
  };
};
