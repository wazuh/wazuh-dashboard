/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import ace from 'brace';
import 'brace/mode/json';
import { Mode } from './input';

jest.mock('./worker', () => ({
  workerUrl: '/console-worker.js',
  workerModule: { id: 'sense_editor/mode/worker', src: '' },
}));

const Document = ace.acequire('ace/document').Document;
const JsonMode = ace.acequire('ace/mode/json').Mode;

const createSession = () => {
  const doc = new Document('');
  return { getDocument: () => doc, setAnnotations: jest.fn(), clearAnnotations: jest.fn() };
};

describe('Console input mode worker', () => {
  const originalCreateObjectURL = URL.createObjectURL;
  const originalWorker = window.Worker;
  let createObjectURL;
  let workerUrls;

  beforeEach(() => {
    createObjectURL = jest.fn(() => 'blob:ace-worker');
    URL.createObjectURL = createObjectURL;
    workerUrls = [];
    window.Worker = function (url) {
      workerUrls.push(url);
      this.postMessage = () => {};
      this.terminate = () => {};
    };
  });

  afterEach(() => {
    URL.createObjectURL = originalCreateObjectURL;
    window.Worker = originalWorker;
  });

  it('starts the Console worker from its file, not from a blob URL', () => {
    new Mode().createWorker(createSession());

    expect(workerUrls).toEqual(['/console-worker.js']);
    expect(createObjectURL).not.toHaveBeenCalled();
  });

  it('restores URL.createObjectURL once the worker is created', () => {
    new Mode().createWorker(createSession());

    expect(URL.createObjectURL).toBe(createObjectURL);
  });

  it('restores URL.createObjectURL when the worker cannot be created', () => {
    window.Worker = function () {
      throw new Error('Worker blocked');
    };

    expect(() => new Mode().createWorker(createSession())).toThrow('Worker blocked');
    expect(URL.createObjectURL).toBe(createObjectURL);
  });

  it('leaves the worker of other Ace modes, such as JSON, to their own blob', () => {
    new Mode().createWorker(createSession());
    new JsonMode().createWorker(createSession());

    expect(workerUrls).toEqual(['/console-worker.js', 'blob:ace-worker']);
    expect(createObjectURL).toHaveBeenCalledTimes(1);
  });
});
