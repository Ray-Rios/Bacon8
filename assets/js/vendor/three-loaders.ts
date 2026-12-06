// three.js model loaders for plugins; see ./three.ts.
export { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
export { FBXLoader } from "three/examples/jsm/loaders/FBXLoader.js";
// Cloning a rigged (skinned) model needs SkeletonUtils.clone: Object3D.clone()
// leaves the copy's meshes bound to the original's bones, so it never animates.
export * as SkeletonUtils from "three/examples/jsm/utils/SkeletonUtils.js";
// GLBs packed with gltf-transform's meshopt step (the Bacon8 humans, hair, items)
// need the decoder: loader.setMeshoptDecoder(MeshoptDecoder).
export { MeshoptDecoder } from "three/examples/jsm/libs/meshopt_decoder.module.js";
// Simplifies a mesh to fewer triangles over the same vertices (Bacon World's far bodies).
export { MeshoptSimplifier } from "meshoptimizer/meshopt_simplifier.module.js";
// A neutral studio light for PBR materials (metal looks black without an environment).
export { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
// GPU-compressed textures (KTX2, Basis Universal): the World models' web copies (2026-12-05, art/pipeline/gltf/
// web_world.mjs). loader.setKTX2Loader(new KTX2Loader().setTranscoderPath(...).detectSupport(renderer)).
export { KTX2Loader } from "three/examples/jsm/loaders/KTX2Loader.js";
// A physical (Preetham) sky dome: Bacon World's daytime sky and the light it casts (sky-system.ts, 2026-12-05).
export { Sky } from "three/examples/jsm/objects/Sky.js";
