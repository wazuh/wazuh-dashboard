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

import { ComponentType } from 'react';
import { PageTitle } from './page_title';
import { PageSubtitle } from './page_subtitle';
import { PageFooter } from './page_footer';

type Id =
  | 'advanced_settings_page_title'
  | 'advanced_settings_page_subtitle'
  | 'advanced_settings_page_footer';

const componentType: { [key: string]: Id } = {
  PAGE_TITLE_COMPONENT: 'advanced_settings_page_title' as Id,
  PAGE_SUBTITLE_COMPONENT: 'advanced_settings_page_subtitle' as Id,
  PAGE_FOOTER_COMPONENT: 'advanced_settings_page_footer' as Id,
};

type RegistryComponent = ComponentType<Record<string, any> | undefined>;

/**
 * A block of custom content rendered at the end of a category of the page, after its
 * settings. `category` is the category key the settings use (the first item of the
 * `category` of the ui settings definition). A category that has no settings is still shown
 * when a section targets it.
 */
export interface CategorySection {
  id: string;
  category: string;
  /** Position among the sections of the same category, lower first. Defaults to 0. */
  order?: number;
  /**
   * Text a search matches, as it does the name and description of a setting: the labels the
   * section shows. Without it, a text search hides the category.
   */
  searchText?: string;
  component: ComponentType<{}>;
}

export class ComponentRegistry {
  static readonly componentType = componentType;
  static readonly defaultRegistry: Record<Id, RegistryComponent> = {
    advanced_settings_page_title: PageTitle,
    advanced_settings_page_subtitle: PageSubtitle,
    advanced_settings_page_footer: PageFooter,
  };

  registry: { [key in Id]?: RegistryComponent } = {};
  private categorySections: CategorySection[] = [];

  /**
   * Attempts to register the provided component, with the ability to optionally allow
   * the component to override an existing one.
   *
   * If the intent is to override, then `allowOverride` must be set to true, otherwise an exception is thrown.
   *
   * @param {*} id the id of the component to register
   * @param {*} component the component
   * @param {*} allowOverride (default: false) - optional flag to allow this component to override a previously registered component
   */
  private register(id: Id, component: RegistryComponent, allowOverride = false) {
    if (!allowOverride && id in this.registry) {
      throw new Error(`Component with id ${id} is already registered.`);
    }

    // Setting a display name if one does not already exist.
    // This enhances the snapshots, as well as the debugging experience.
    if (!component.displayName) {
      component.displayName = id;
    }

    this.registry[id] = component;
  }

  /**
   * Retrieve a registered component by its ID.
   * If the component does not exist, then an exception is thrown.
   *
   * @param {*} id the ID of the component to retrieve
   */
  private get(id: Id): RegistryComponent {
    return this.registry[id] || ComponentRegistry.defaultRegistry[id];
  }

  /**
   * Registers a section that is rendered at the end of a category of the page.
   * The id must be unique: registering it twice throws.
   */
  private registerCategorySection(section: CategorySection) {
    if (this.categorySections.some(({ id }) => id === section.id)) {
      throw new Error(`Category section with id ${section.id} is already registered.`);
    }

    this.categorySections.push(section);
  }

  /**
   * Retrieves the registered sections. Without `category` it returns all of them. They are
   * sorted by `order`, keeping the registration order for equal values.
   */
  private getCategorySections(category?: string): CategorySection[] {
    return this.categorySections
      .filter((section) => category === undefined || section.category === category)
      .sort((a, b) => (a.order ?? 0) - (b.order ?? 0));
  }

  setup = {
    componentType: ComponentRegistry.componentType,
    register: this.register.bind(this),
    registerCategorySection: this.registerCategorySection.bind(this),
  };

  start = {
    componentType: ComponentRegistry.componentType,
    get: this.get.bind(this),
    getCategorySections: this.getCategorySections.bind(this),
  };
}
