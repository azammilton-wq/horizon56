// Where rain cannot fall: under the station roofs and inside the train.
uniform mat4 station_in[2];   // world to station
uniform vec3 station_middle;  // middle of the sheltered box in station space
uniform vec3 station_half;
uniform mat4 car_in[3];       // world to car, for the cars nearest the camera
uniform vec3 car_middle;
uniform vec3 car_half;
uniform int cars = 0;

bool under_roof(vec3 world) {
	for (int i = 0; i < 2; i++) {
		vec3 p = abs((station_in[i] * vec4(world, 1.0)).xyz - station_middle);
		if (all(lessThan(p, station_half))) {
			return true;
		}
	}
	return false;
}

bool in_train(vec3 world) {
	for (int i = 0; i < cars; i++) {
		vec3 p = abs((car_in[i] * vec4(world, 1.0)).xyz - car_middle);
		if (all(lessThan(p, car_half))) {
			return true;
		}
	}
	return false;
}

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}
