/*
 * SPDX-License-Identifier: Apache-2.0
 *
 * The OpenSearch Contributors require contributions made to
 * this file be licensed under the Apache-2.0 license or a
 * compatible open source license.
 *
 * Any modifications Copyright OpenSearch Contributors. See
 * GitHub history for details.
 */

/*
 * Licensed to Elasticsearch B.V. under one or more contributor
 * license agreements. See the NOTICE file distributed with
 * this work for additional information regarding copyright
 * ownership. Elasticsearch B.V. licenses this file to you under
 * the Apache License, Version 2.0 (the "License"); you may
 * not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied.  See the License for the
 * specific language governing permissions and limitations
 * under the License.
 */

import { combineLatest, Observable } from 'rxjs';
import { map } from 'rxjs/operators';
// Wazuh: used to fold the nested overrides into dotted setting keys
import { isPlainObject } from 'lodash';
import { firstValueFrom, mapToObject } from '@osd/std';

import { CoreService } from '../../types';
import { CoreContext } from '../core_context';
import { Logger } from '../logging';
import { SavedObjectsClientContract } from '../saved_objects/types';
import { InternalSavedObjectsServiceSetup } from '../saved_objects';
import { InternalHttpServiceSetup } from '../http';
import { UiSettingsConfigType, config as uiConfigDefinition } from './ui_settings_config';
import { UiSettingsClient } from './ui_settings_client';
import {
  InternalUiSettingsServiceSetup,
  InternalUiSettingsServiceStart,
  UiSettingsParams,
} from './types';
import { uiSettingsType } from './saved_objects';
import { registerRoutes } from './routes';
import { getCoreSettings } from './settings';
import { PermissionControlledUiSettingsWrapper } from './saved_objects/permission_controlled_ui_settings_wrapper';
import {
  savedObjectsConfig as savedObjectsDefinition,
  SavedObjectsConfigType,
} from '../saved_objects/saved_objects_config';
import {
  PERMISSION_CONTROLLED_UI_SETTINGS_WRAPPER_ID,
  PERMISSION_CONTROLLED_UI_SETTINGS_WRAPPER_PRIORITY,
} from './utils';
import { getAIFeaturesSetting } from './settings/ai_features';
// Wazuh: used to show the AI features setting only when the indexer has ML Commons
import { InternalOpenSearchServiceStart } from '../opensearch';
import { ENABLE_AI_FEATURES } from '../../utils/constants';

// Wazuh: component name of the ML Commons plugin in the indexer
const ML_COMMONS_PLUGIN = 'opensearch-ml';
const ML_COMMONS_CHECK_RETRY_MS = 30000;

export interface SetupDeps {
  http: InternalHttpServiceSetup;
  savedObjects: InternalSavedObjectsServiceSetup;
}

// Wazuh
export interface StartDeps {
  opensearch?: InternalOpenSearchServiceStart;
}

/** @internal */
export class UiSettingsService
  implements CoreService<InternalUiSettingsServiceSetup, InternalUiSettingsServiceStart> {
  private readonly log: Logger;
  private readonly config$: Observable<[UiSettingsConfigType, SavedObjectsConfigType]>;
  private readonly uiSettingsDefaults = new Map<string, UiSettingsParams>();
  private overrides: Record<string, any> = {};
  // Wazuh: pending retry of the ML Commons check
  private mlCommonsCheckTimer?: NodeJS.Timeout;

  constructor(private readonly coreContext: CoreContext) {
    this.log = coreContext.logger.get('ui-settings-service');

    this.config$ = combineLatest([
      coreContext.configService.atPath<UiSettingsConfigType>(uiConfigDefinition.path),
      coreContext.configService.atPath<SavedObjectsConfigType>(savedObjectsDefinition.path),
    ]);
  }

  public async setup({ http, savedObjects }: SetupDeps): Promise<InternalUiSettingsServiceSetup> {
    this.log.debug('Setting up ui settings service');

    savedObjects.registerType(uiSettingsType);
    registerRoutes(http.createRouter(''));
    this.register(getCoreSettings());

    const config = await firstValueFrom(
      this.config$.pipe(
        map(([uiSettingsConfig, savedObjectsConfig]) => {
          return { uiSettingsConfig, savedObjectsConfig };
        })
      )
    );

    this.overrides = config.uiSettingsConfig.overrides || {};

    // Use uiSettings.defaults from the config file
    this.validateAndUpdateConfiguredDefaults(config.uiSettingsConfig.defaults);

    const permissionControlledUiSettingsWrapper = new PermissionControlledUiSettingsWrapper(
      config.savedObjectsConfig.permission.enabled
    );

    savedObjects.addClientWrapper(
      PERMISSION_CONTROLLED_UI_SETTINGS_WRAPPER_PRIORITY,
      PERMISSION_CONTROLLED_UI_SETTINGS_WRAPPER_ID,
      permissionControlledUiSettingsWrapper.wrapperFactory
    );

    this.register(getAIFeaturesSetting());

    return {
      register: this.register.bind(this),
    };
  }

  public async start({ opensearch }: StartDeps = {}): Promise<InternalUiSettingsServiceStart> {
    // Wazuh: the plugins register their settings on setup, so all the keys are known here
    this.overrides = this.foldNestedOverrides(this.overrides);
    this.validatesDefinitions();
    this.validatesOverrides();

    // Wazuh: the check runs in the background so the start does not wait for the indexer
    if (opensearch) {
      this.showAIFeaturesSettingWithMLCommons(opensearch);
    }

    return {
      asScopedToClient: this.getScopedClientFactory(),
    };
  }

  public async stop() {
    // Wazuh
    clearTimeout(this.mlCommonsCheckTimer);
  }

  /**
   * Wazuh: the AI features setting only controls features that need the ML Commons plugin in the
   * indexer, which the Wazuh indexer does not include. The setting is registered as read-only, so
   * Advanced settings hides it, and is shown when the indexer has ML Commons. The check retries
   * until the indexer answers. Installing ML Commons later requires restarting the dashboard.
   */
  private async showAIFeaturesSettingWithMLCommons(opensearch: InternalOpenSearchServiceStart) {
    try {
      const { body } = await opensearch.client.asInternalUser.cat.plugins<
        Array<{ component: string }>
      >({ format: 'json' });
      const definition = this.uiSettingsDefaults.get(ENABLE_AI_FEATURES);
      if (definition && body.some(({ component }) => component === ML_COMMONS_PLUGIN)) {
        this.uiSettingsDefaults.set(ENABLE_AI_FEATURES, { ...definition, readonly: false });
        this.log.debug('ML Commons found in the indexer, showing the AI features setting');
      }
    } catch (error) {
      this.log.debug(`Could not check the ML Commons plugin, retrying: ${error.message}`);
      this.mlCommonsCheckTimer = setTimeout(
        () => this.showAIFeaturesSettingWithMLCommons(opensearch),
        ML_COMMONS_CHECK_RETRY_MS
      );
    }
  }

  private getScopedClientFactory(): (
    savedObjectsClient: SavedObjectsClientContract
  ) => UiSettingsClient {
    const { version, buildNum } = this.coreContext.env.packageInfo;
    return (savedObjectsClient: SavedObjectsClientContract) =>
      new UiSettingsClient({
        type: 'config',
        id: version,
        buildNum,
        savedObjectsClient,
        defaults: mapToObject(this.uiSettingsDefaults),
        overrides: this.overrides,
        log: this.log,
      });
  }

  private register(settings: Record<string, UiSettingsParams> = {}) {
    Object.entries(settings).forEach(([key, value]) => {
      if (this.uiSettingsDefaults.has(key)) {
        throw new Error(`uiSettings for the key [${key}] has been already registered`);
      }
      this.uiSettingsDefaults.set(key, value);
    });
  }

  private validatesDefinitions() {
    for (const [key, definition] of this.uiSettingsDefaults) {
      if (definition.schema) {
        definition.schema.validate(definition.value, {}, `ui settings defaults [${key}]`);
      }
    }
  }

  /**
   * Wazuh: the config loader expands every dotted key into nested objects, so an override such as
   * `uiSettings.overrides.enrollment.dns` arrives as `{ enrollment: { dns } }`. A setting key can
   * contain dots, so a nested object under a key that is not registered is folded back into the
   * dotted keys, when at least one of them is a registered setting. Anything else is kept as it
   * is, and the same object is returned when nothing is folded.
   */
  private foldNestedOverrides(overrides: Record<string, any>): Record<string, any> {
    const fold = (key: string, value: unknown): Array<[string, unknown]> => {
      if (this.uiSettingsDefaults.has(key) || !isPlainObject(value)) {
        return [[key, value]];
      }

      const nested = value as Record<string, unknown>;
      const entries = Object.entries(nested).flatMap(([nestedKey, nestedValue]) =>
        fold(`${key}.${nestedKey}`, nestedValue)
      );

      return entries.some(([entryKey]) => this.uiSettingsDefaults.has(entryKey))
        ? entries
        : [[key, value]];
    };

    const folded = Object.entries(overrides).flatMap(([key, value]) => fold(key, value));

    return folded.every(([key]) => Object.prototype.hasOwnProperty.call(overrides, key))
      ? overrides
      : Object.fromEntries(folded);
  }

  private validatesOverrides() {
    for (const [key, value] of Object.entries(this.overrides)) {
      const definition = this.uiSettingsDefaults.get(key);
      if (definition?.schema) {
        definition.schema.validate(value, {}, `ui settings overrides [${key}]`);
      }
    }
  }

  private validateAndUpdateConfiguredDefaults(defaults: Record<string, any> = {}) {
    for (const [key, value] of Object.entries(defaults)) {
      const definition = this.uiSettingsDefaults.get(key);
      if (!definition)
        throw new Error(`[ui settings defaults [${key}]: expected key to be have been registered`);

      if (definition.schema) {
        definition.schema.validate(value, {}, `ui settings configuration [${key}]`);
      }
      definition.value = value;
    }
  }
}
