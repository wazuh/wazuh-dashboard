/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

export class ScheduledIntervalTask {
  private _interval: any;
  public status = 'not_started';
  /** Timestamp (ms) of the next tick of the timer, or null when the task is not started. */
  public nextRunAt: number | null = null;
  constructor(private fn: Function, private time: number) {
    this.run = this.run.bind(this);
  }
  private async run() {
    // The timer ticks every `time` ms regardless of how long the checks take
    this.nextRunAt = Date.now() + this.time;
    this.status = 'started';
    const results = await this.fn();
    this.status = 'finished';
    return results;
  }
  start() {
    this.nextRunAt = Date.now() + this.time;
    this._interval = setInterval(this.run, this.time);
  }
  stop() {
    if (this._interval) {
      clearInterval(this._interval);
    }
    this.nextRunAt = null;
  }
}
